#include "archive_core.h"
#include "zip_crypto.h"

#include <zlib.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <memory>
#include <string>
#include <sys/stat.h>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#endif

namespace fs = std::filesystem;

namespace hazip {

namespace {

constexpr size_t kChunkSize = 65536;
constexpr uint32_t kZipLocalSig = 0x04034B50u;
constexpr uint32_t kZipCentralSig = 0x02014B50u;
constexpr uint32_t kZipEocdSig = 0x06054B50u;
constexpr uint32_t kZip64EocdSig = 0x06064B50u;
constexpr uint32_t kZip64LocatorSig = 0x07064B50u;
constexpr uint16_t kZipFlagEncrypted = 0x0001u;
constexpr uint16_t kZipFlagStrongEnc = 0x0040u;
constexpr uint16_t kZipFlagUtf8 = 0x0800u;
constexpr uint16_t kZipExtraZip64 = 0x0001u;

#ifdef _WIN32
std::wstring Utf8ToWide(const std::string& utf8Str) {
    if (utf8Str.empty()) {
        return L"";
    }
    int wideLen = MultiByteToWideChar(
        CP_UTF8, 0, utf8Str.data(), static_cast<int>(utf8Str.size()), nullptr, 0);
    if (wideLen <= 0) {
        wideLen = MultiByteToWideChar(
            CP_ACP, 0, utf8Str.data(), static_cast<int>(utf8Str.size()), nullptr, 0);
        if (wideLen <= 0) {
            return L"";
        }
        std::wstring wideOut(static_cast<size_t>(wideLen), L'\0');
        MultiByteToWideChar(
            CP_ACP, 0, utf8Str.data(), static_cast<int>(utf8Str.size()), wideOut.data(), wideLen);
        return wideOut;
    }
    std::wstring wideOut(static_cast<size_t>(wideLen), L'\0');
    MultiByteToWideChar(
        CP_UTF8, 0, utf8Str.data(), static_cast<int>(utf8Str.size()), wideOut.data(), wideLen);
    return wideOut;
}

std::string WideToUtf8(const std::wstring& wideStr) {
    if (wideStr.empty()) {
        return "";
    }
    int utf8Len = WideCharToMultiByte(
        CP_UTF8, 0, wideStr.data(), static_cast<int>(wideStr.size()), nullptr, 0, nullptr, nullptr);
    if (utf8Len <= 0) {
        return "";
    }
    std::string utf8Out(static_cast<size_t>(utf8Len), '\0');
    WideCharToMultiByte(
        CP_UTF8, 0, wideStr.data(), static_cast<int>(wideStr.size()), utf8Out.data(), utf8Len, nullptr, nullptr);
    return utf8Out;
}
#endif

fs::path PathFromUtf8(const std::string& utf8Path) {
#ifdef _WIN32
    return fs::path(Utf8ToWide(utf8Path));
#else
    return fs::path(utf8Path);
#endif
}

std::string PathToUtf8(const fs::path& fsPath) {
#ifdef _WIN32
    return WideToUtf8(fsPath.wstring());
#else
    return fsPath.string();
#endif
}

FILE* OpenFileUtf8(const std::string& utf8Path, const char* mode) {
#ifdef _WIN32
    return _wfopen(Utf8ToWide(utf8Path).c_str(), Utf8ToWide(mode).c_str());
#else
    return std::fopen(utf8Path.c_str(), mode);
#endif
}

bool SeekFile64(FILE* filePtr, uint64_t offset, int origin) {
#ifdef _WIN32
    return _fseeki64(filePtr, static_cast<__int64>(offset), origin) == 0;
#else
    return fseeko(filePtr, static_cast<off_t>(offset), origin) == 0;
#endif
}

int64_t TellFile64(FILE* filePtr) {
#ifdef _WIN32
    return static_cast<int64_t>(_ftelli64(filePtr));
#else
    return static_cast<int64_t>(ftello(filePtr));
#endif
}

bool GetFileSize64(FILE* filePtr, uint64_t& outSize) {
#ifdef _WIN32
    if (_fseeki64(filePtr, 0, SEEK_END) != 0) {
        return false;
    }
    __int64 endPos = _ftelli64(filePtr);
    if (endPos < 0) {
        return false;
    }
    outSize = static_cast<uint64_t>(endPos);
    return _fseeki64(filePtr, 0, SEEK_SET) == 0;
#else
    if (fseeko(filePtr, 0, SEEK_END) != 0) {
        return false;
    }
    off_t endPos = ftello(filePtr);
    if (endPos < 0) {
        return false;
    }
    outSize = static_cast<uint64_t>(endPos);
    return fseeko(filePtr, 0, SEEK_SET) == 0;
#endif
}

int64_t GetPathMtimeSec(const fs::path& fsPath) {
#ifdef _WIN32
    struct _stat64 statBuf{};
    if (_wstat64(fsPath.c_str(), &statBuf) != 0) {
        return 0;
    }
    return static_cast<int64_t>(statBuf.st_mtime);
#else
    struct stat statBuf{};
    if (stat(fsPath.c_str(), &statBuf) != 0) {
        return 0;
    }
    return static_cast<int64_t>(statBuf.st_mtime);
#endif
}

struct FileGuard {
    FILE* handle = nullptr;
    explicit FileGuard(FILE* fp = nullptr) : handle(fp) {}
    ~FileGuard() {
        if (handle != nullptr) {
            std::fclose(handle);
        }
    }
    FileGuard(const FileGuard&) = delete;
    FileGuard& operator=(const FileGuard&) = delete;
    FILE* Release() {
        FILE* prev = handle;
        handle = nullptr;
        return prev;
    }
};

struct InflateGuard {
    z_stream* stream = nullptr;
    explicit InflateGuard(z_stream* zs) : stream(zs) {}
    ~InflateGuard() {
        if (stream != nullptr) {
            inflateEnd(stream);
        }
    }
    InflateGuard(const InflateGuard&) = delete;
    InflateGuard& operator=(const InflateGuard&) = delete;
};

struct DeflateGuard {
    z_stream* stream = nullptr;
    explicit DeflateGuard(z_stream* zs) : stream(zs) {}
    ~DeflateGuard() {
        if (stream != nullptr) {
            deflateEnd(stream);
        }
    }
    DeflateGuard(const DeflateGuard&) = delete;
    DeflateGuard& operator=(const DeflateGuard&) = delete;
};

uint16_t ReadU16LE(const uint8_t* ptr) {
    return static_cast<uint16_t>(ptr[0]) |
           (static_cast<uint16_t>(ptr[1]) << 8);
}

uint32_t ReadU32LE(const uint8_t* ptr) {
    return static_cast<uint32_t>(ptr[0]) |
           (static_cast<uint32_t>(ptr[1]) << 8) |
           (static_cast<uint32_t>(ptr[2]) << 16) |
           (static_cast<uint32_t>(ptr[3]) << 24);
}

uint64_t ReadU64LE(const uint8_t* ptr) {
    uint64_t result = 0;
    for (size_t byteIdx = 0; byteIdx < 8; ++byteIdx) {
        result |= (static_cast<uint64_t>(ptr[byteIdx]) << (byteIdx * 8));
    }
    return result;
}

void WriteU16LE(uint8_t* ptr, uint16_t val) {
    ptr[0] = static_cast<uint8_t>(val & 0xFFu);
    ptr[1] = static_cast<uint8_t>((val >> 8) & 0xFFu);
}

void WriteU32LE(uint8_t* ptr, uint32_t val) {
    ptr[0] = static_cast<uint8_t>(val & 0xFFu);
    ptr[1] = static_cast<uint8_t>((val >> 8) & 0xFFu);
    ptr[2] = static_cast<uint8_t>((val >> 16) & 0xFFu);
    ptr[3] = static_cast<uint8_t>((val >> 24) & 0xFFu);
}

void WriteU64LE(uint8_t* ptr, uint64_t val) {
    for (size_t byteIdx = 0; byteIdx < 8; ++byteIdx) {
        ptr[byteIdx] = static_cast<uint8_t>((val >> (byteIdx * 8)) & 0xFFu);
    }
}

std::string ToLowerAscii(const std::string& input) {
    std::string out = input;
    for (char& ch : out) {
        ch = static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
    }
    return out;
}

bool EndsWithIgnoreCase(const std::string& text, const std::string& suffix) {
    if (text.size() < suffix.size()) {
        return false;
    }
    std::string tail = ToLowerAscii(text.substr(text.size() - suffix.size()));
    return tail == ToLowerAscii(suffix);
}

int64_t DosToUnixMs(uint16_t dosTime, uint16_t dosDate) {
    if (dosDate == 0) {
        return 0;
    }
    std::tm tmVal{};
    tmVal.tm_sec = (dosTime & 0x1Fu) * 2;
    tmVal.tm_min = (dosTime >> 5) & 0x3Fu;
    tmVal.tm_hour = (dosTime >> 11) & 0x1Fu;
    int day = dosDate & 0x1Fu;
    int month = (dosDate >> 5) & 0x0Fu;
    int year = ((dosDate >> 9) & 0x7Fu) + 1980;
    tmVal.tm_mday = (day >= 1 && day <= 31) ? day : 1;
    tmVal.tm_mon = (month >= 1 && month <= 12) ? (month - 1) : 0;
    tmVal.tm_year = year - 1900;
    tmVal.tm_isdst = -1;
    std::time_t unixSec = std::mktime(&tmVal);
    if (unixSec < 0) {
        return 0;
    }
    return static_cast<int64_t>(unixSec) * 1000;
}

void UnixToDos(int64_t unixSec, uint16_t& outDosTime, uint16_t& outDosDate) {
    if (unixSec <= 0) {
        unixSec = static_cast<int64_t>(std::time(nullptr));
    }
    std::time_t rawTime = static_cast<std::time_t>(unixSec);
    std::tm localTm{};
#ifdef _WIN32
    if (localtime_s(&localTm, &rawTime) != 0) {
        outDosTime = 0;
        outDosDate = static_cast<uint16_t>((1u << 5) | 1u);
        return;
    }
#else
    if (localtime_r(&rawTime, &localTm) == nullptr) {
        outDosTime = 0;
        outDosDate = static_cast<uint16_t>((1u << 5) | 1u);
        return;
    }
#endif
    int year = localTm.tm_year + 1900;
    if (year < 1980) {
        year = 1980;
    } else if (year > 2107) {
        year = 2107;
    }
    uint16_t secHalf = static_cast<uint16_t>(std::clamp(localTm.tm_sec / 2, 0, 29));
    uint16_t minute = static_cast<uint16_t>(std::clamp(localTm.tm_min, 0, 59));
    uint16_t hour = static_cast<uint16_t>(std::clamp(localTm.tm_hour, 0, 23));
    uint16_t day = static_cast<uint16_t>(std::clamp(localTm.tm_mday, 1, 31));
    uint16_t month = static_cast<uint16_t>(std::clamp(localTm.tm_mon + 1, 1, 12));
    uint16_t dosYear = static_cast<uint16_t>(year - 1980);

    outDosTime = static_cast<uint16_t>((hour << 11) | (minute << 5) | secHalf);
    outDosDate = static_cast<uint16_t>((dosYear << 9) | (month << 5) | day);
}

bool IsAllZeroBlock(const uint8_t* data, size_t len) {
    for (size_t idx = 0; idx < len; ++idx) {
        if (data[idx] != 0) {
            return false;
        }
    }
    return true;
}

bool ParseTarOctalField(const uint8_t* ptr, size_t len, uint64_t& outVal) {
    size_t pos = 0;
    while (pos < len && (ptr[pos] == ' ' || ptr[pos] == '\0')) {
        ++pos;
    }
    if (pos == len) {
        outVal = 0;
        return false;
    }
    bool hasDigit = false;
    uint64_t acc = 0;
    while (pos < len && ptr[pos] != ' ' && ptr[pos] != '\0') {
        if (ptr[pos] < '0' || ptr[pos] > '7') {
            return false;
        }
        hasDigit = true;
        acc = (acc << 3) | static_cast<uint64_t>(ptr[pos] - '0');
        ++pos;
    }
    outVal = acc;
    return hasDigit;
}

bool ParseTarNumericField(const uint8_t* ptr, size_t len, uint64_t& outVal) {
    if (len == 0) {
        outVal = 0;
        return true;
    }
    if ((ptr[0] & 0x80u) != 0u) {
        if ((ptr[0] & 0x40u) != 0u) {
            return false;
        }
        uint64_t acc = static_cast<uint64_t>(ptr[0] & 0x7Fu);
        for (size_t idx = 1; idx < len; ++idx) {
            if (acc > (UINT64_MAX >> 8)) {
                return false;
            }
            acc = (acc << 8) | static_cast<uint64_t>(ptr[idx]);
        }
        outVal = acc;
        return true;
    }
    size_t pos = 0;
    while (pos < len && (ptr[pos] == ' ' || ptr[pos] == '\0')) {
        ++pos;
    }
    if (pos == len) {
        outVal = 0;
        return true;
    }
    uint64_t acc = 0;
    while (pos < len && ptr[pos] != ' ' && ptr[pos] != '\0') {
        if (ptr[pos] < '0' || ptr[pos] > '7') {
            return false;
        }
        acc = (acc << 3) | static_cast<uint64_t>(ptr[pos] - '0');
        ++pos;
    }
    outVal = acc;
    return true;
}

bool IsValidTarHeader(const uint8_t hdr[512]) {
    if (IsAllZeroBlock(hdr, 512)) {
        return false;
    }
    uint64_t storedChecksum = 0;
    if (!ParseTarOctalField(hdr + 148, 8, storedChecksum)) {
        return false;
    }
    uint64_t unsignedSum = 0;
    int64_t signedSum = 0;
    for (size_t idx = 0; idx < 512; ++idx) {
        uint8_t byteVal = (idx >= 148 && idx < 156) ? static_cast<uint8_t>(' ') : hdr[idx];
        unsignedSum += byteVal;
        signedSum += static_cast<int8_t>(byteVal);
    }
    return storedChecksum == unsignedSum ||
           (signedSum >= 0 && storedChecksum == static_cast<uint64_t>(signedSum));
}

std::string ExtractTarFixedString(const uint8_t* ptr, size_t maxLen) {
    size_t actualLen = 0;
    while (actualLen < maxLen && ptr[actualLen] != '\0') {
        ++actualLen;
    }
    return std::string(reinterpret_cast<const char*>(ptr), actualLen);
}

std::string FormatFromExtension(const std::string& path) {
    if (EndsWithIgnoreCase(path, ".tar.gz") || EndsWithIgnoreCase(path, ".tgz")) {
        return "tar.gz";
    }
    if (EndsWithIgnoreCase(path, ".zip") || EndsWithIgnoreCase(path, ".cbz")) {
        return "zip";
    }
    if (EndsWithIgnoreCase(path, ".tar")) {
        return "tar";
    }
    if (EndsWithIgnoreCase(path, ".gz")) {
        return "gz";
    }
    return "unknown";
}

std::string StripTrailingSlashes(const std::string& inputPath) {
    std::string trimmed = inputPath;
    while (trimmed.size() > 1 && (trimmed.back() == '/' || trimmed.back() == '\\')) {
#ifdef _WIN32
        if (trimmed.size() == 3 && std::isalpha(static_cast<unsigned char>(trimmed[0])) && trimmed[1] == ':') {
            break;
        }
#endif
        trimmed.pop_back();
    }
    return trimmed;
}

std::string BasenameOfSafePath(const std::string& safeRel) {
    size_t slashPos = safeRel.find_last_of('/');
    if (slashPos == std::string::npos) {
        return safeRel;
    }
    return safeRel.substr(slashPos + 1);
}

bool IsDotOnlyPath(const std::string& rawPath) {
    std::string normalized = rawPath;
    std::replace(normalized.begin(), normalized.end(), '\\', '/');
    while (!normalized.empty() && normalized.back() == '/') {
        normalized.pop_back();
    }
    return normalized == "." || normalized.empty();
}

ArchiveOpResult MakeOpError(const std::string& code, const std::string& message) {
    ArchiveOpResult res;
    res.ok = false;
    res.processedFiles = 0;
    res.totalBytes = 0;
    res.errorCode = code;
    res.errorMessage = message;
    return res;
}

ArchiveListResult MakeListError(
    const std::string& format,
    const std::string& code,
    const std::string& message) {
    ArchiveListResult res;
    res.ok = false;
    res.format = format;
    res.errorCode = code;
    res.errorMessage = message;
    return res;
}

bool EnsureParentDirExists(const fs::path& filePath, std::string& outErrMsg) {
    fs::path parentDir = filePath.parent_path();
    if (parentDir.empty()) {
        return true;
    }
    std::error_code ec;
    if (!fs::exists(parentDir, ec)) {
        fs::create_directories(parentDir, ec);
        if (ec) {
            outErrMsg = "Failed to create directory: " + PathToUtf8(parentDir);
            return false;
        }
    }
    return true;
}

bool EnsureDirExists(const fs::path& dirPath, std::string& outErrMsg) {
    std::error_code ec;
    if (!fs::exists(dirPath, ec)) {
        fs::create_directories(dirPath, ec);
        if (ec) {
            outErrMsg = "Failed to create directory: " + PathToUtf8(dirPath);
            return false;
        }
    }
    return true;
}

void RemoveFileQuietly(const fs::path& filePath) {
    std::error_code ec;
    fs::remove(filePath, ec);
}

bool ReadExact(FILE* fp, void* dst, size_t len) {
    if (len == 0) {
        return true;
    }
    return std::fread(dst, 1, len, fp) == len;
}

bool WriteExact(FILE* fp, const void* src, size_t len) {
    if (len == 0) {
        return true;
    }
    return std::fwrite(src, 1, len, fp) == len;
}

// ============================================================================
// ZIP Engine
// ============================================================================

struct ZipCentralEntry {
    ArchiveEntryInfo info;
    uint16_t flags = 0;
    uint16_t methodId = 0;
    uint16_t dosTime = 0;
    uint16_t dosDate = 0;
    uint64_t localHeaderOffset = 0;
};

bool ReadZipCentralDirectory(
    FILE* fp,
    uint64_t fileSize,
    std::vector<ZipCentralEntry>& outEntries,
    std::string& outErrCode,
    std::string& outErrMsg) {
    outEntries.clear();
    if (fileSize < 22) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "File is too small to be a valid ZIP archive.";
        return false;
    }

    const uint64_t maxSearchLen = std::min<uint64_t>(fileSize, 65557ULL);
    const uint64_t searchStart = fileSize - maxSearchLen;
    if (!SeekFile64(fp, searchStart, SEEK_SET)) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed to seek for ZIP EOCD.";
        return false;
    }

    std::vector<uint8_t> tail(static_cast<size_t>(maxSearchLen));
    if (!ReadExact(fp, tail.data(), tail.size())) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed to read ZIP tail.";
        return false;
    }

    int64_t eocdRelPos = -1;
    for (size_t pos = tail.size() - 22 + 1; pos > 0; --pos) {
        size_t idx = pos - 1;
        if (ReadU32LE(tail.data() + idx) == kZipEocdSig) {
            uint16_t commentLen = ReadU16LE(tail.data() + idx + 20);
            if (idx + 22 + static_cast<size_t>(commentLen) == tail.size()) {
                eocdRelPos = static_cast<int64_t>(idx);
                break;
            }
        }
    }
    if (eocdRelPos < 0) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "ZIP End of Central Directory record not found.";
        return false;
    }

    const uint8_t* eocdPtr = tail.data() + eocdRelPos;
    const uint64_t eocdAbsOffset = searchStart + static_cast<uint64_t>(eocdRelPos);
    uint64_t totalEntries = ReadU16LE(eocdPtr + 10);
    uint64_t cdSize = ReadU32LE(eocdPtr + 12);
    uint64_t cdOffset = ReadU32LE(eocdPtr + 16);

    if (eocdAbsOffset >= 20) {
        uint8_t locBuf[20]{};
        if (!SeekFile64(fp, eocdAbsOffset - 20, SEEK_SET) || !ReadExact(fp, locBuf, 20)) {
            outErrCode = ErrorCode::kIoError;
            outErrMsg = "Failed to read potential ZIP64 locator.";
            return false;
        }
        if (ReadU32LE(locBuf) == kZip64LocatorSig) {
            uint64_t zip64EocdOffset = ReadU64LE(locBuf + 8);
            if (zip64EocdOffset + 56 > eocdAbsOffset - 20) {
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "Invalid ZIP64 EOCD offset.";
                return false;
            }
            uint8_t z64Buf[56]{};
            if (!SeekFile64(fp, zip64EocdOffset, SEEK_SET) || !ReadExact(fp, z64Buf, 56)) {
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed to read ZIP64 EOCD.";
                return false;
            }
            if (ReadU32LE(z64Buf) != kZip64EocdSig) {
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "Invalid ZIP64 EOCD signature.";
                return false;
            }
            totalEntries = ReadU64LE(z64Buf + 32);
            cdSize = ReadU64LE(z64Buf + 40);
            cdOffset = ReadU64LE(z64Buf + 48);
        }
    }

    if (cdOffset > fileSize || cdSize > fileSize - cdOffset) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "ZIP Central Directory bounds exceed file size.";
        return false;
    }

    if (totalEntries == 0) {
        return true;
    }

    if (totalEntries > 1000000ULL) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "ZIP entry count exceeds safe limit.";
        return false;
    }

    if (!SeekFile64(fp, cdOffset, SEEK_SET)) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed to seek to ZIP Central Directory.";
        return false;
    }

    std::vector<uint8_t> cdBuf(static_cast<size_t>(cdSize));
    if (!ReadExact(fp, cdBuf.data(), cdBuf.size())) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed to read ZIP Central Directory.";
        return false;
    }

    size_t cursor = 0;
    outEntries.reserve(static_cast<size_t>(totalEntries));
    for (uint64_t idx = 0; idx < totalEntries; ++idx) {
        if (cursor + 46 > cdBuf.size()) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Truncated ZIP Central Directory entry.";
            return false;
        }
        const uint8_t* rec = cdBuf.data() + cursor;
        if (ReadU32LE(rec) != kZipCentralSig) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Invalid ZIP Central Directory signature.";
            return false;
        }
        uint16_t flags = ReadU16LE(rec + 8);
        uint16_t methodId = ReadU16LE(rec + 10);
        uint16_t dosTime = ReadU16LE(rec + 12);
        uint16_t dosDate = ReadU16LE(rec + 14);
        uint32_t crc32Val = ReadU32LE(rec + 16);
        uint64_t compSize = ReadU32LE(rec + 20);
        uint64_t uncompSize = ReadU32LE(rec + 24);
        uint16_t nameLen = ReadU16LE(rec + 28);
        uint16_t extraLen = ReadU16LE(rec + 30);
        uint16_t commentLen = ReadU16LE(rec + 32);
        uint32_t extAttrs = ReadU32LE(rec + 38);
        uint64_t localOffset = ReadU32LE(rec + 42);

        size_t nextCursor = cursor + 46 + nameLen + extraLen + commentLen;
        if (nextCursor > cdBuf.size()) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Truncated ZIP Central Directory variable fields.";
            return false;
        }

        std::string rawName(reinterpret_cast<const char*>(rec + 46), nameLen);

        if (compSize == 0xFFFFFFFFULL || uncompSize == 0xFFFFFFFFULL || localOffset == 0xFFFFFFFFULL) {
            size_t extraPos = cursor + 46 + nameLen;
            size_t extraEnd = extraPos + extraLen;
            while (extraPos + 4 <= extraEnd) {
                uint16_t fieldId = ReadU16LE(cdBuf.data() + extraPos);
                uint16_t fieldSize = ReadU16LE(cdBuf.data() + extraPos + 2);
                extraPos += 4;
                if (extraPos + fieldSize > extraEnd) {
                    break;
                }
                if (fieldId == kZipExtraZip64) {
                    size_t z64Pos = extraPos;
                    if (uncompSize == 0xFFFFFFFFULL && z64Pos + 8 <= extraPos + fieldSize) {
                        uncompSize = ReadU64LE(cdBuf.data() + z64Pos);
                        z64Pos += 8;
                    }
                    if (compSize == 0xFFFFFFFFULL && z64Pos + 8 <= extraPos + fieldSize) {
                        compSize = ReadU64LE(cdBuf.data() + z64Pos);
                        z64Pos += 8;
                    }
                    if (localOffset == 0xFFFFFFFFULL && z64Pos + 8 <= extraPos + fieldSize) {
                        localOffset = ReadU64LE(cdBuf.data() + z64Pos);
                    }
                    break;
                }
                extraPos += fieldSize;
            }
        }

        bool isDir = false;
        if (!rawName.empty() && (rawName.back() == '/' || rawName.back() == '\\')) {
            isDir = true;
        } else if ((extAttrs & 0x10u) != 0u && uncompSize == 0) {
            isDir = true;
        } else if (((extAttrs >> 16) & 0xF000u) == 0x4000u) {
            isDir = true;
        }

        ZipCentralEntry entry;
        entry.info.index = static_cast<int32_t>(idx);
        entry.info.rawName = std::move(rawName);
        entry.info.isUtf8 = (flags & kZipFlagUtf8) != 0u;
        entry.info.isDirectory = isDir;
        entry.info.compressedSize = compSize;
        entry.info.uncompressedSize = uncompSize;
        entry.info.modifiedTimeMs = DosToUnixMs(dosTime, dosDate);
        entry.info.crc32 = crc32Val;
        entry.info.isEncrypted = (flags & kZipFlagEncrypted) != 0u;
        if (methodId == 0) {
            entry.info.method = "Store";
        } else if (methodId == 8) {
            entry.info.method = "Deflate";
        } else if (methodId == 99) {
            entry.info.method = "AES";
        } else {
            entry.info.method = "Method-" + std::to_string(methodId);
        }
        entry.flags = flags;
        entry.methodId = methodId;
        entry.dosTime = dosTime;
        entry.dosDate = dosDate;
        entry.localHeaderOffset = localOffset;

        outEntries.push_back(std::move(entry));
        cursor = nextCursor;
    }

    return true;
}

bool ExtractSingleZipEntry(
    FILE* fp,
    const ZipCentralEntry& entry,
    const fs::path& destFilePath,
    const std::string& password,
    uint64_t& outWritten,
    std::string& outErrCode,
    std::string& outErrMsg) {
    outWritten = 0;

    if ((entry.flags & kZipFlagStrongEnc) != 0u || entry.methodId == 99) {
        outErrCode = ErrorCode::kUnsupportedFormat;
        outErrMsg = "Unsupported ZIP encryption method (AES/strong encryption is not supported).";
        return false;
    }
    if (entry.methodId != 0 && entry.methodId != 8) {
        outErrCode = ErrorCode::kUnsupportedFormat;
        outErrMsg = "Unsupported ZIP compression method: " + entry.info.method;
        return false;
    }

    if (!SeekFile64(fp, entry.localHeaderOffset, SEEK_SET)) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "Failed to seek to ZIP local file header.";
        return false;
    }
    uint8_t localHdr[30]{};
    if (!ReadExact(fp, localHdr, 30)) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "Failed to read ZIP local file header.";
        return false;
    }
    if (ReadU32LE(localHdr) != kZipLocalSig) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "Invalid ZIP local file header signature.";
        return false;
    }
    uint16_t localNameLen = ReadU16LE(localHdr + 26);
    uint16_t localExtraLen = ReadU16LE(localHdr + 28);
    uint64_t payloadOffset = entry.localHeaderOffset + 30ULL + localNameLen + localExtraLen;
    if (!SeekFile64(fp, payloadOffset, SEEK_SET)) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "Failed to seek to ZIP entry payload.";
        return false;
    }

    uint64_t payloadRemaining = entry.info.compressedSize;
    ZipCrypto crypto;
    if (entry.info.isEncrypted) {
        if (password.empty()) {
            outErrCode = ErrorCode::kPasswordRequired;
            outErrMsg = "Archive entry is password-protected.";
            return false;
        }
        if (payloadRemaining < 12) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Encrypted ZIP entry is missing encryption header.";
            return false;
        }
        uint8_t encHdr[12]{};
        if (!ReadExact(fp, encHdr, 12)) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Failed to read ZIP encryption header.";
            return false;
        }
        payloadRemaining -= 12;
        crypto.InitKeys(password);
        if (!crypto.VerifyHeader(encHdr, entry.info.crc32, entry.dosTime, entry.flags)) {
            outErrCode = ErrorCode::kWrongPassword;
            outErrMsg = "Incorrect password for ZIP archive.";
            return false;
        }
    }

    if (entry.methodId == 0 && payloadRemaining != entry.info.uncompressedSize) {
        outErrCode = entry.info.isEncrypted ? ErrorCode::kWrongPassword : ErrorCode::kCorruptArchive;
        outErrMsg = "Stored ZIP entry size mismatch.";
        return false;
    }

    std::string dirErr;
    if (!EnsureParentDirExists(destFilePath, dirErr)) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = dirErr;
        return false;
    }

    FILE* outFp = OpenFileUtf8(PathToUtf8(destFilePath), "wb");
    if (outFp == nullptr) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed to create extracted file: " + PathToUtf8(destFilePath);
        return false;
    }
    FileGuard outGuard(outFp);

    auto closeAndRemoveOut = [&]() {
        if (outGuard.handle != nullptr) {
            std::fclose(outGuard.Release());
        }
        RemoveFileQuietly(destFilePath);
    };

    std::vector<uint8_t> inBuf(kChunkSize);
    std::vector<uint8_t> outBuf(kChunkSize);
    uint32_t runningCrc = static_cast<uint32_t>(crc32(0L, Z_NULL, 0));
    uint64_t totalWritten = 0;

    if (entry.methodId == 0) {
        while (payloadRemaining > 0) {
            size_t toRead = static_cast<size_t>(std::min<uint64_t>(payloadRemaining, kChunkSize));
            if (!ReadExact(fp, inBuf.data(), toRead)) {
                closeAndRemoveOut();
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "Truncated ZIP stored payload.";
                return false;
            }
            if (entry.info.isEncrypted) {
                crypto.DecryptBuffer(inBuf.data(), toRead);
            }
            if (!WriteExact(outFp, inBuf.data(), toRead)) {
                closeAndRemoveOut();
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed writing extracted file.";
                return false;
            }
            runningCrc = static_cast<uint32_t>(crc32(runningCrc, inBuf.data(), static_cast<uInt>(toRead)));
            totalWritten += toRead;
            payloadRemaining -= toRead;
        }
    } else if (!(payloadRemaining == 0 && entry.info.uncompressedSize == 0 && entry.info.crc32 == 0)) {
        z_stream zs{};
        if (inflateInit2(&zs, -MAX_WBITS) != Z_OK) {
            closeAndRemoveOut();
            outErrCode = ErrorCode::kIoError;
            outErrMsg = "Failed to initialize zlib inflate.";
            return false;
        }
        InflateGuard infGuard(&zs);

        bool reachedEnd = false;
        while (!reachedEnd) {
            if (zs.avail_in == 0 && payloadRemaining > 0) {
                size_t toRead = static_cast<size_t>(std::min<uint64_t>(payloadRemaining, kChunkSize));
                if (!ReadExact(fp, inBuf.data(), toRead)) {
                    closeAndRemoveOut();
                    outErrCode = ErrorCode::kCorruptArchive;
                    outErrMsg = "Truncated ZIP deflate payload.";
                    return false;
                }
                if (entry.info.isEncrypted) {
                    crypto.DecryptBuffer(inBuf.data(), toRead);
                }
                zs.next_in = inBuf.data();
                zs.avail_in = static_cast<uInt>(toRead);
                payloadRemaining -= toRead;
            } else if (zs.avail_in == 0 && payloadRemaining == 0) {
                break;
            }

            do {
                zs.next_out = outBuf.data();
                zs.avail_out = static_cast<uInt>(outBuf.size());
                int zRet = inflate(&zs, Z_NO_FLUSH);
                size_t produced = outBuf.size() - static_cast<size_t>(zs.avail_out);
                if (produced > 0) {
                    if (!WriteExact(outFp, outBuf.data(), produced)) {
                        closeAndRemoveOut();
                        outErrCode = ErrorCode::kIoError;
                        outErrMsg = "Failed writing deflated output.";
                        return false;
                    }
                    runningCrc = static_cast<uint32_t>(
                        crc32(runningCrc, outBuf.data(), static_cast<uInt>(produced)));
                    totalWritten += produced;
                }
                if (zRet == Z_STREAM_END) {
                    reachedEnd = true;
                    break;
                }
                if (zRet != Z_OK && zRet != Z_BUF_ERROR) {
                    closeAndRemoveOut();
                    outErrCode = entry.info.isEncrypted ? ErrorCode::kWrongPassword : ErrorCode::kCorruptArchive;
                    outErrMsg = entry.info.isEncrypted
                                    ? "Incorrect password or corrupted encrypted ZIP stream."
                                    : "Corrupted ZIP deflate stream.";
                    return false;
                }
            } while (zs.avail_out == 0);
        }

        if (!reachedEnd) {
            closeAndRemoveOut();
            outErrCode = entry.info.isEncrypted ? ErrorCode::kWrongPassword : ErrorCode::kCorruptArchive;
            outErrMsg = entry.info.isEncrypted
                            ? "Incorrect password or incomplete ZIP deflate stream."
                            : "Incomplete ZIP deflate stream.";
            return false;
        }
    }

    if (std::fflush(outFp) != 0) {
        closeAndRemoveOut();
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed flushing extracted file.";
        return false;
    }

    if (runningCrc != entry.info.crc32 || totalWritten != entry.info.uncompressedSize) {
        closeAndRemoveOut();
        outErrCode = entry.info.isEncrypted ? ErrorCode::kWrongPassword : ErrorCode::kCorruptArchive;
        outErrMsg = entry.info.isEncrypted
                        ? "Incorrect password (CRC32/size verification failed)."
                        : "ZIP entry CRC32 or uncompressed size mismatch.";
        return false;
    }

    outWritten = totalWritten;
    return true;
}

ArchiveListResult ListZipArchive(const std::string& archivePath) {
    FILE* fp = OpenFileUtf8(archivePath, "rb");
    if (fp == nullptr) {
        return MakeListError("zip", ErrorCode::kIoError, "Cannot open ZIP archive.");
    }
    FileGuard guard(fp);
    uint64_t fileSize = 0;
    if (!GetFileSize64(fp, fileSize)) {
        return MakeListError("zip", ErrorCode::kIoError, "Cannot determine ZIP archive size.");
    }

    std::vector<ZipCentralEntry> cdEntries;
    std::string errCode;
    std::string errMsg;
    if (!ReadZipCentralDirectory(fp, fileSize, cdEntries, errCode, errMsg)) {
        return MakeListError("zip", errCode, errMsg);
    }

    ArchiveListResult result;
    result.ok = true;
    result.format = "zip";
    result.totalEntries = static_cast<int32_t>(cdEntries.size());
    result.entries.reserve(cdEntries.size());
    for (const auto& entry : cdEntries) {
        result.totalCompressedSize += entry.info.compressedSize;
        result.totalUncompressedSize += entry.info.uncompressedSize;
        if (entry.info.isEncrypted) {
            result.isEncrypted = true;
        }
        result.entries.push_back(entry.info);
    }
    return result;
}

ArchiveOpResult ExtractZipAll(
    const std::string& archivePath,
    const std::string& destDir,
    const std::string& password) {
    if (destDir.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Destination directory cannot be empty.");
    }
    FILE* fp = OpenFileUtf8(archivePath, "rb");
    if (fp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot open ZIP archive.");
    }
    FileGuard guard(fp);
    uint64_t fileSize = 0;
    if (!GetFileSize64(fp, fileSize)) {
        return MakeOpError(ErrorCode::kIoError, "Cannot determine ZIP file size.");
    }

    std::vector<ZipCentralEntry> cdEntries;
    std::string errCode;
    std::string errMsg;
    if (!ReadZipCentralDirectory(fp, fileSize, cdEntries, errCode, errMsg)) {
        return MakeOpError(errCode, errMsg);
    }

    const fs::path destRoot = PathFromUtf8(destDir);
    if (!EnsureDirExists(destRoot, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }

    ArchiveOpResult opResult;
    opResult.ok = true;

    for (const auto& entry : cdEntries) {
        if (entry.info.isDirectory && IsDotOnlyPath(entry.info.rawName)) {
            continue;
        }
        std::string safeRel;
        if (!SanitizeRelativePath(entry.info.rawName, safeRel)) {
            return MakeOpError(
                ErrorCode::kPathTraversal,
                "Unsafe path detected in ZIP archive: " + entry.info.rawName);
        }
        fs::path targetPath = destRoot / PathFromUtf8(safeRel);
        if (entry.info.isDirectory) {
            if (!EnsureDirExists(targetPath, errMsg)) {
                return MakeOpError(ErrorCode::kIoError, errMsg);
            }
            continue;
        }

        uint64_t written = 0;
        if (!ExtractSingleZipEntry(fp, entry, targetPath, password, written, errCode, errMsg)) {
            return MakeOpError(errCode, errMsg);
        }
        opResult.processedFiles += 1;
        opResult.totalBytes += written;
    }

    return opResult;
}

ArchiveOpResult ExtractZipEntry(
    const std::string& archivePath,
    int32_t entryIndex,
    const std::string& destFilePath,
    const std::string& password) {
    if (entryIndex < 0 || destFilePath.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Invalid entry index or destination path.");
    }
    FILE* fp = OpenFileUtf8(archivePath, "rb");
    if (fp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot open ZIP archive.");
    }
    FileGuard guard(fp);
    uint64_t fileSize = 0;
    if (!GetFileSize64(fp, fileSize)) {
        return MakeOpError(ErrorCode::kIoError, "Cannot determine ZIP file size.");
    }

    std::vector<ZipCentralEntry> cdEntries;
    std::string errCode;
    std::string errMsg;
    if (!ReadZipCentralDirectory(fp, fileSize, cdEntries, errCode, errMsg)) {
        return MakeOpError(errCode, errMsg);
    }

    if (static_cast<size_t>(entryIndex) >= cdEntries.size()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "ZIP entry index out of range.");
    }

    const ZipCentralEntry& entry = cdEntries[static_cast<size_t>(entryIndex)];
    if (entry.info.isDirectory) {
        if (!EnsureDirExists(PathFromUtf8(destFilePath), errMsg)) {
            return MakeOpError(ErrorCode::kIoError, errMsg);
        }
        ArchiveOpResult dirRes;
        dirRes.ok = true;
        return dirRes;
    }

    uint64_t written = 0;
    if (!ExtractSingleZipEntry(fp, entry, PathFromUtf8(destFilePath), password, written, errCode, errMsg)) {
        return MakeOpError(errCode, errMsg);
    }

    ArchiveOpResult res;
    res.ok = true;
    res.processedFiles = 1;
    res.totalBytes = written;
    return res;
}

ArchiveOpResult ExtractZipEntries(
    const std::string& archivePath,
    const std::vector<int32_t>& entryIndices,
    const std::string& destDir,
    bool preservePaths,
    const std::string& password) {
    if (destDir.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Destination directory cannot be empty.");
    }
    FILE* fp = OpenFileUtf8(archivePath, "rb");
    if (fp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot open ZIP archive.");
    }
    FileGuard guard(fp);
    uint64_t fileSize = 0;
    if (!GetFileSize64(fp, fileSize)) {
        return MakeOpError(ErrorCode::kIoError, "Cannot determine ZIP file size.");
    }

    std::vector<ZipCentralEntry> cdEntries;
    std::string errCode;
    std::string errMsg;
    if (!ReadZipCentralDirectory(fp, fileSize, cdEntries, errCode, errMsg)) {
        return MakeOpError(errCode, errMsg);
    }

    for (int32_t idx : entryIndices) {
        if (idx < 0 || static_cast<size_t>(idx) >= cdEntries.size()) {
            return MakeOpError(ErrorCode::kInvalidArgs, "Entry index out of range.");
        }
    }

    const fs::path destRoot = PathFromUtf8(destDir);
    if (!EnsureDirExists(destRoot, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }

    ArchiveOpResult opResult;
    opResult.ok = true;

    std::unordered_set<int32_t> seen;
    for (int32_t idx : entryIndices) {
        if (!seen.insert(idx).second) {
            continue;
        }
        const ZipCentralEntry& entry = cdEntries[static_cast<size_t>(idx)];
        if (entry.info.isDirectory && IsDotOnlyPath(entry.info.rawName)) {
            continue;
        }
        std::string safeRel;
        if (!SanitizeRelativePath(entry.info.rawName, safeRel)) {
            return MakeOpError(
                ErrorCode::kPathTraversal,
                "Unsafe path detected in ZIP archive: " + entry.info.rawName);
        }

        if (entry.info.isDirectory) {
            if (preservePaths) {
                if (!EnsureDirExists(destRoot / PathFromUtf8(safeRel), errMsg)) {
                    return MakeOpError(ErrorCode::kIoError, errMsg);
                }
            }
            continue;
        }

        std::string targetRel = preservePaths ? safeRel : BasenameOfSafePath(safeRel);
        if (targetRel.empty()) {
            continue;
        }
        fs::path targetPath = destRoot / PathFromUtf8(targetRel);
        uint64_t written = 0;
        if (!ExtractSingleZipEntry(fp, entry, targetPath, password, written, errCode, errMsg)) {
            return MakeOpError(errCode, errMsg);
        }
        opResult.processedFiles += 1;
        opResult.totalBytes += written;
    }

    return opResult;
}

// ============================================================================
// Shared Input Collection for Compression
// ============================================================================

struct SourceItem {
    fs::path diskPath;
    std::string archivePath;
    bool isDirectory = false;
    uint64_t fileSize = 0;
    int64_t mtimeSec = 0;
};

bool CollectSourceItems(
    const std::vector<std::string>& sourcePaths,
    std::vector<SourceItem>& outItems,
    std::string& outErrCode,
    std::string& outErrMsg) {
    outItems.clear();
    if (sourcePaths.empty()) {
        outErrCode = ErrorCode::kInvalidArgs;
        outErrMsg = "No source paths provided.";
        return false;
    }

    for (const std::string& rawSrc : sourcePaths) {
        if (rawSrc.empty()) {
            outErrCode = ErrorCode::kInvalidArgs;
            outErrMsg = "Source path cannot be empty.";
            return false;
        }
        std::string cleanedSrc = StripTrailingSlashes(rawSrc);
        fs::path srcFsPath = PathFromUtf8(cleanedSrc);
        std::error_code ec;
        if (!fs::exists(srcFsPath, ec)) {
            outErrCode = ErrorCode::kIoError;
            outErrMsg = "Source path does not exist: " + rawSrc;
            return false;
        }

        fs::path basePath = srcFsPath.filename();
        if (basePath.empty()) {
            fs::path absNorm = fs::absolute(srcFsPath, ec).lexically_normal();
            basePath = absNorm.filename();
        }
        std::string baseName = PathToUtf8(basePath);
        if (baseName.empty() || baseName == "." || baseName == "..") {
            baseName = "root";
        }

        if (fs::is_directory(srcFsPath, ec)) {
            SourceItem rootDir;
            rootDir.diskPath = srcFsPath;
            rootDir.archivePath = baseName + "/";
            rootDir.isDirectory = true;
            rootDir.mtimeSec = GetPathMtimeSec(srcFsPath);
            outItems.push_back(std::move(rootDir));

            fs::recursive_directory_iterator it(srcFsPath, ec);
            if (ec) {
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed to enumerate directory: " + rawSrc;
                return false;
            }
            for (const auto& dirEntry : it) {
                std::error_code relEc;
                fs::path relPath = fs::relative(dirEntry.path(), srcFsPath, relEc);
                if (relEc) {
                    continue;
                }
                std::string relUtf8 = PathToUtf8(relPath);
                std::replace(relUtf8.begin(), relUtf8.end(), '\\', '/');
                if (relUtf8.empty() || relUtf8 == ".") {
                    continue;
                }
                if (dirEntry.is_directory(relEc)) {
                    SourceItem item;
                    item.diskPath = dirEntry.path();
                    item.archivePath = baseName + "/" + relUtf8 + "/";
                    item.isDirectory = true;
                    item.mtimeSec = GetPathMtimeSec(dirEntry.path());
                    outItems.push_back(std::move(item));
                } else if (dirEntry.is_regular_file(relEc)) {
                    uint64_t fsize = dirEntry.file_size(relEc);
                    if (relEc) {
                        outErrCode = ErrorCode::kIoError;
                        outErrMsg = "Failed to stat file: " + PathToUtf8(dirEntry.path());
                        return false;
                    }
                    SourceItem item;
                    item.diskPath = dirEntry.path();
                    item.archivePath = baseName + "/" + relUtf8;
                    item.isDirectory = false;
                    item.fileSize = fsize;
                    item.mtimeSec = GetPathMtimeSec(dirEntry.path());
                    outItems.push_back(std::move(item));
                }
            }
        } else if (fs::is_regular_file(srcFsPath, ec)) {
            uint64_t fsize = fs::file_size(srcFsPath, ec);
            if (ec) {
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed to get file size: " + rawSrc;
                return false;
            }
            SourceItem item;
            item.diskPath = srcFsPath;
            item.archivePath = baseName;
            item.isDirectory = false;
            item.fileSize = fsize;
            item.mtimeSec = GetPathMtimeSec(srcFsPath);
            outItems.push_back(std::move(item));
        } else {
            outErrCode = ErrorCode::kInvalidArgs;
            outErrMsg = "Unsupported source file type: " + rawSrc;
            return false;
        }
    }

    std::sort(
        outItems.begin(),
        outItems.end(),
        [](const SourceItem& lhs, const SourceItem& rhs) {
            return lhs.archivePath < rhs.archivePath;
        });
    return true;
}

bool ComputeFileCrc32(const fs::path& filePath, uint32_t& outCrc32, uint64_t& outSize) {
    FILE* fp = OpenFileUtf8(PathToUtf8(filePath), "rb");
    if (fp == nullptr) {
        return false;
    }
    FileGuard guard(fp);
    std::vector<uint8_t> buf(kChunkSize);
    uint32_t crc = static_cast<uint32_t>(crc32(0L, Z_NULL, 0));
    uint64_t total = 0;
    while (true) {
        size_t bytesRead = std::fread(buf.data(), 1, buf.size(), fp);
        if (bytesRead > 0) {
            crc = static_cast<uint32_t>(crc32(crc, buf.data(), static_cast<uInt>(bytesRead)));
            total += bytesRead;
        }
        if (bytesRead < buf.size()) {
            if (std::ferror(fp) != 0) {
                return false;
            }
            break;
        }
    }
    outCrc32 = crc;
    outSize = total;
    return true;
}

ArchiveOpResult CompressZip(
    const std::vector<std::string>& sourcePaths,
    const std::string& outputArchivePath,
    int32_t level,
    const std::string& password) {
    std::vector<SourceItem> items;
    std::string errCode;
    std::string errMsg;
    if (!CollectSourceItems(sourcePaths, items, errCode, errMsg)) {
        return MakeOpError(errCode, errMsg);
    }

    int32_t effectiveLevel = std::clamp(level, 0, 9);
    const fs::path outPath = PathFromUtf8(outputArchivePath);
    if (!EnsureParentDirExists(outPath, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }

    FILE* outFp = OpenFileUtf8(outputArchivePath, "wb");
    if (outFp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot create output ZIP archive.");
    }
    FileGuard outGuard(outFp);

    struct WrittenRecord {
        std::string archivePath;
        bool isDirectory = false;
        uint16_t flags = 0;
        uint16_t methodId = 0;
        uint16_t dosTime = 0;
        uint16_t dosDate = 0;
        uint32_t crc32 = 0;
        uint64_t compressedSize = 0;
        uint64_t uncompressedSize = 0;
        uint64_t localHeaderOffset = 0;
    };

    std::vector<WrittenRecord> records;
    records.reserve(items.size());
    std::vector<uint8_t> inBuf(kChunkSize);
    std::vector<uint8_t> outBuf(kChunkSize);

    int32_t processedFiles = 0;
    uint64_t totalPlainBytes = 0;

    auto failAndCleanup = [&](const std::string& code, const std::string& msg) {
        if (outGuard.handle != nullptr) {
            std::fclose(outGuard.Release());
        }
        RemoveFileQuietly(outPath);
        return MakeOpError(code, msg);
    };

    for (const auto& item : items) {
        if (item.archivePath.size() > 65535u) {
            return failAndCleanup(ErrorCode::kInvalidArgs, "Entry path exceeds ZIP 64KB limit.");
        }

        int64_t headerPos = TellFile64(outFp);
        if (headerPos < 0) {
            return failAndCleanup(ErrorCode::kIoError, "Failed to query output ZIP position.");
        }
        uint64_t localHeaderOffset = static_cast<uint64_t>(headerPos);

        uint16_t dosTime = 0;
        uint16_t dosDate = 0;
        UnixToDos(item.mtimeSec, dosTime, dosDate);

        uint16_t flags = kZipFlagUtf8;
        bool encryptEntry = (!item.isDirectory && !password.empty());
        if (encryptEntry) {
            flags |= kZipFlagEncrypted;
        }
        uint16_t methodId = (!item.isDirectory && effectiveLevel > 0) ? 8u : 0u;
        uint16_t versionNeeded = (item.fileSize >= 0xFFFFFFFFULL || localHeaderOffset >= 0xFFFFFFFFULL) ? 45u : 20u;

        uint32_t preCrc32 = 0;
        uint64_t uncompSize = item.isDirectory ? 0 : item.fileSize;
        if (encryptEntry) {
            uint64_t measuredSize = 0;
            if (!ComputeFileCrc32(item.diskPath, preCrc32, measuredSize)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed to read source file: " + PathToUtf8(item.diskPath));
            }
            uncompSize = measuredSize;
        }

        bool useZip64Local = (uncompSize >= 0xFFFF0000ULL || localHeaderOffset >= 0xFFFFFFFFULL);
        uint16_t localExtraLen = useZip64Local ? 20u : 0u;

        uint8_t localHdr[30]{};
        WriteU32LE(localHdr + 0, kZipLocalSig);
        WriteU16LE(localHdr + 4, versionNeeded);
        WriteU16LE(localHdr + 6, flags);
        WriteU16LE(localHdr + 8, methodId);
        WriteU16LE(localHdr + 10, dosTime);
        WriteU16LE(localHdr + 12, dosDate);
        WriteU32LE(localHdr + 14, preCrc32);
        WriteU32LE(localHdr + 18, useZip64Local ? 0xFFFFFFFFu : 0u);
        WriteU32LE(localHdr + 22, useZip64Local ? 0xFFFFFFFFu : static_cast<uint32_t>(uncompSize));
        WriteU16LE(localHdr + 26, static_cast<uint16_t>(item.archivePath.size()));
        WriteU16LE(localHdr + 28, localExtraLen);

        if (!WriteExact(outFp, localHdr, 30) ||
            !WriteExact(outFp, item.archivePath.data(), item.archivePath.size())) {
            return failAndCleanup(ErrorCode::kIoError, "Failed writing ZIP local header.");
        }

        if (useZip64Local) {
            uint8_t z64Local[20]{};
            WriteU16LE(z64Local + 0, kZipExtraZip64);
            WriteU16LE(z64Local + 2, 16u);
            WriteU64LE(z64Local + 4, uncompSize);
            WriteU64LE(z64Local + 12, 0ULL);
            if (!WriteExact(outFp, z64Local, 20)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing ZIP64 local extra.");
            }
        }

        uint32_t finalCrc32 = 0;
        uint64_t finalCompSize = 0;
        uint64_t finalUncompSize = 0;

        if (!item.isDirectory) {
            int64_t payloadStartPos = TellFile64(outFp);
            if (payloadStartPos < 0) {
                return failAndCleanup(ErrorCode::kIoError, "Failed to query ZIP payload offset.");
            }

            ZipCrypto crypto;
            if (encryptEntry) {
                crypto.InitKeys(password);
                uint8_t encHdr[12]{};
                crypto.GenerateHeader(encHdr, preCrc32);
                if (!WriteExact(outFp, encHdr, 12)) {
                    return failAndCleanup(ErrorCode::kIoError, "Failed writing ZipCrypto header.");
                }
            }

            FILE* srcFp = OpenFileUtf8(PathToUtf8(item.diskPath), "rb");
            if (srcFp == nullptr) {
                return failAndCleanup(ErrorCode::kIoError, "Cannot open source file: " + PathToUtf8(item.diskPath));
            }
            FileGuard srcGuard(srcFp);

            uint32_t runningCrc = static_cast<uint32_t>(crc32(0L, Z_NULL, 0));
            uint64_t readTotal = 0;

            if (methodId == 0) {
                while (true) {
                    size_t bytesRead = std::fread(inBuf.data(), 1, inBuf.size(), srcFp);
                    if (bytesRead > 0) {
                        runningCrc = static_cast<uint32_t>(
                            crc32(runningCrc, inBuf.data(), static_cast<uInt>(bytesRead)));
                        readTotal += bytesRead;
                        if (encryptEntry) {
                            crypto.EncryptBuffer(inBuf.data(), bytesRead);
                        }
                        if (!WriteExact(outFp, inBuf.data(), bytesRead)) {
                            return failAndCleanup(ErrorCode::kIoError, "Failed writing ZIP stored data.");
                        }
                    }
                    if (bytesRead < inBuf.size()) {
                        if (std::ferror(srcFp) != 0) {
                            return failAndCleanup(ErrorCode::kIoError, "Error reading source file.");
                        }
                        break;
                    }
                }
            } else {
                z_stream zs{};
                if (deflateInit2(&zs, effectiveLevel, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
                    return failAndCleanup(ErrorCode::kIoError, "Failed initializing zlib deflate.");
                }
                DeflateGuard defGuard(&zs);

                bool eofReached = false;
                while (!eofReached) {
                    size_t bytesRead = std::fread(inBuf.data(), 1, inBuf.size(), srcFp);
                    if (bytesRead < inBuf.size()) {
                        if (std::ferror(srcFp) != 0) {
                            return failAndCleanup(ErrorCode::kIoError, "Error reading source file.");
                        }
                        eofReached = true;
                    }
                    if (bytesRead > 0) {
                        runningCrc = static_cast<uint32_t>(
                            crc32(runningCrc, inBuf.data(), static_cast<uInt>(bytesRead)));
                        readTotal += bytesRead;
                    }

                    zs.next_in = inBuf.data();
                    zs.avail_in = static_cast<uInt>(bytesRead);
                    int flushMode = eofReached ? Z_FINISH : Z_NO_FLUSH;

                    do {
                        zs.next_out = outBuf.data();
                        zs.avail_out = static_cast<uInt>(outBuf.size());
                        int zRet = deflate(&zs, flushMode);
                        if (zRet == Z_STREAM_ERROR) {
                            return failAndCleanup(ErrorCode::kIoError, "zlib deflate failed.");
                        }
                        size_t produced = outBuf.size() - static_cast<size_t>(zs.avail_out);
                        if (produced > 0) {
                            if (encryptEntry) {
                                crypto.EncryptBuffer(outBuf.data(), produced);
                            }
                            if (!WriteExact(outFp, outBuf.data(), produced)) {
                                return failAndCleanup(ErrorCode::kIoError, "Failed writing deflated ZIP data.");
                            }
                        }
                    } while (zs.avail_out == 0);
                }
            }

            int64_t payloadEndPos = TellFile64(outFp);
            if (payloadEndPos < payloadStartPos) {
                return failAndCleanup(ErrorCode::kIoError, "Invalid ZIP payload end offset.");
            }
            finalCrc32 = runningCrc;
            finalCompSize = static_cast<uint64_t>(payloadEndPos - payloadStartPos);
            finalUncompSize = readTotal;

            if (!SeekFile64(outFp, localHeaderOffset + 14, SEEK_SET)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed seeking back to patch ZIP local header.");
            }
            uint8_t patchBuf[12]{};
            WriteU32LE(patchBuf + 0, finalCrc32);
            WriteU32LE(patchBuf + 4, useZip64Local ? 0xFFFFFFFFu : static_cast<uint32_t>(finalCompSize));
            WriteU32LE(patchBuf + 8, useZip64Local ? 0xFFFFFFFFu : static_cast<uint32_t>(finalUncompSize));
            if (!WriteExact(outFp, patchBuf, 12)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed patching ZIP local header.");
            }

            if (useZip64Local) {
                if (!SeekFile64(outFp, localHeaderOffset + 30 + item.archivePath.size() + 4, SEEK_SET)) {
                    return failAndCleanup(ErrorCode::kIoError, "Failed seeking to ZIP64 local extra.");
                }
                uint8_t z64Sizes[16]{};
                WriteU64LE(z64Sizes + 0, finalUncompSize);
                WriteU64LE(z64Sizes + 8, finalCompSize);
                if (!WriteExact(outFp, z64Sizes, 16)) {
                    return failAndCleanup(ErrorCode::kIoError, "Failed patching ZIP64 local extra.");
                }
            }

            if (!SeekFile64(outFp, static_cast<uint64_t>(payloadEndPos), SEEK_SET)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed seeking back to ZIP payload end.");
            }

            processedFiles += 1;
            totalPlainBytes += finalUncompSize;
        }

        WrittenRecord rec;
        rec.archivePath = item.archivePath;
        rec.isDirectory = item.isDirectory;
        rec.flags = flags;
        rec.methodId = methodId;
        rec.dosTime = dosTime;
        rec.dosDate = dosDate;
        rec.crc32 = finalCrc32;
        rec.compressedSize = finalCompSize;
        rec.uncompressedSize = finalUncompSize;
        rec.localHeaderOffset = localHeaderOffset;
        records.push_back(std::move(rec));
    }

    int64_t cdStartPos = TellFile64(outFp);
    if (cdStartPos < 0) {
        return failAndCleanup(ErrorCode::kIoError, "Failed getting ZIP Central Directory offset.");
    }
    uint64_t cdOffset = static_cast<uint64_t>(cdStartPos);

    for (const auto& rec : records) {
        bool needUncomp64 = rec.uncompressedSize >= 0xFFFFFFFFULL;
        bool needComp64 = rec.compressedSize >= 0xFFFFFFFFULL;
        bool needOffset64 = rec.localHeaderOffset >= 0xFFFFFFFFULL;
        uint16_t extraPayloadLen = static_cast<uint16_t>(
            (needUncomp64 ? 8 : 0) + (needComp64 ? 8 : 0) + (needOffset64 ? 8 : 0));
        uint16_t cdExtraLen = extraPayloadLen > 0 ? static_cast<uint16_t>(4 + extraPayloadLen) : 0u;
        uint16_t versionNeeded = cdExtraLen > 0 ? 45u : 20u;
        uint16_t versionMadeBy = (3u << 8) | versionNeeded;
        uint32_t extAttrs = rec.isDirectory ? (0x10u | (0040755u << 16)) : (0x20u | (0100644u << 16));

        uint8_t cdHdr[46]{};
        WriteU32LE(cdHdr + 0, kZipCentralSig);
        WriteU16LE(cdHdr + 4, versionMadeBy);
        WriteU16LE(cdHdr + 6, versionNeeded);
        WriteU16LE(cdHdr + 8, rec.flags);
        WriteU16LE(cdHdr + 10, rec.methodId);
        WriteU16LE(cdHdr + 12, rec.dosTime);
        WriteU16LE(cdHdr + 14, rec.dosDate);
        WriteU32LE(cdHdr + 16, rec.crc32);
        WriteU32LE(cdHdr + 20, needComp64 ? 0xFFFFFFFFu : static_cast<uint32_t>(rec.compressedSize));
        WriteU32LE(cdHdr + 24, needUncomp64 ? 0xFFFFFFFFu : static_cast<uint32_t>(rec.uncompressedSize));
        WriteU16LE(cdHdr + 28, static_cast<uint16_t>(rec.archivePath.size()));
        WriteU16LE(cdHdr + 30, cdExtraLen);
        WriteU16LE(cdHdr + 32, 0u);
        WriteU16LE(cdHdr + 34, 0u);
        WriteU16LE(cdHdr + 36, 0u);
        WriteU32LE(cdHdr + 38, extAttrs);
        WriteU32LE(cdHdr + 42, needOffset64 ? 0xFFFFFFFFu : static_cast<uint32_t>(rec.localHeaderOffset));

        if (!WriteExact(outFp, cdHdr, 46) ||
            !WriteExact(outFp, rec.archivePath.data(), rec.archivePath.size())) {
            return failAndCleanup(ErrorCode::kIoError, "Failed writing ZIP Central Directory.");
        }

        if (cdExtraLen > 0) {
            uint8_t extraBuf[28]{};
            WriteU16LE(extraBuf + 0, kZipExtraZip64);
            WriteU16LE(extraBuf + 2, extraPayloadLen);
            size_t pos = 4;
            if (needUncomp64) {
                WriteU64LE(extraBuf + pos, rec.uncompressedSize);
                pos += 8;
            }
            if (needComp64) {
                WriteU64LE(extraBuf + pos, rec.compressedSize);
                pos += 8;
            }
            if (needOffset64) {
                WriteU64LE(extraBuf + pos, rec.localHeaderOffset);
                pos += 8;
            }
            if (!WriteExact(outFp, extraBuf, pos)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing ZIP64 CD extra.");
            }
        }
    }

    int64_t cdEndPos = TellFile64(outFp);
    if (cdEndPos < cdStartPos) {
        return failAndCleanup(ErrorCode::kIoError, "Failed getting ZIP CD end offset.");
    }
    uint64_t cdSize = static_cast<uint64_t>(cdEndPos) - cdOffset;
    uint64_t entryCount = static_cast<uint64_t>(records.size());
    bool needZip64Eocd = (entryCount >= 0xFFFFULL || cdSize >= 0xFFFFFFFFULL || cdOffset >= 0xFFFFFFFFULL);

    if (needZip64Eocd) {
        uint64_t z64EocdOffset = static_cast<uint64_t>(cdEndPos);
        uint8_t z64Eocd[56]{};
        WriteU32LE(z64Eocd + 0, kZip64EocdSig);
        WriteU64LE(z64Eocd + 4, 44ULL);
        WriteU16LE(z64Eocd + 12, (3u << 8) | 45u);
        WriteU16LE(z64Eocd + 14, 45u);
        WriteU32LE(z64Eocd + 16, 0u);
        WriteU32LE(z64Eocd + 20, 0u);
        WriteU64LE(z64Eocd + 24, entryCount);
        WriteU64LE(z64Eocd + 32, entryCount);
        WriteU64LE(z64Eocd + 40, cdSize);
        WriteU64LE(z64Eocd + 48, cdOffset);

        uint8_t z64Loc[20]{};
        WriteU32LE(z64Loc + 0, kZip64LocatorSig);
        WriteU32LE(z64Loc + 4, 0u);
        WriteU64LE(z64Loc + 8, z64EocdOffset);
        WriteU32LE(z64Loc + 16, 1u);

        if (!WriteExact(outFp, z64Eocd, 56) || !WriteExact(outFp, z64Loc, 20)) {
            return failAndCleanup(ErrorCode::kIoError, "Failed writing ZIP64 EOCD.");
        }
    }

    uint8_t eocd[22]{};
    WriteU32LE(eocd + 0, kZipEocdSig);
    WriteU16LE(eocd + 4, 0u);
    WriteU16LE(eocd + 6, 0u);
    WriteU16LE(eocd + 8, entryCount >= 0xFFFFULL ? 0xFFFFu : static_cast<uint16_t>(entryCount));
    WriteU16LE(eocd + 10, entryCount >= 0xFFFFULL ? 0xFFFFu : static_cast<uint16_t>(entryCount));
    WriteU32LE(eocd + 12, cdSize >= 0xFFFFFFFFULL ? 0xFFFFFFFFu : static_cast<uint32_t>(cdSize));
    WriteU32LE(eocd + 16, cdOffset >= 0xFFFFFFFFULL ? 0xFFFFFFFFu : static_cast<uint32_t>(cdOffset));
    WriteU16LE(eocd + 20, 0u);

    if (!WriteExact(outFp, eocd, 22) || std::fflush(outFp) != 0) {
        return failAndCleanup(ErrorCode::kIoError, "Failed writing ZIP EOCD.");
    }

    ArchiveOpResult res;
    res.ok = true;
    res.processedFiles = processedFiles;
    res.totalBytes = totalPlainBytes;
    return res;
}

// ============================================================================
// TAR & TAR.GZ Engine
// ============================================================================

class TarByteSource {
public:
    TarByteSource(FILE* fp, uint64_t fileSize, bool isGzip)
        : fp_(fp), fileSize_(fileSize), isGzip_(isGzip), inBuf_(kChunkSize) {
        if (isGzip_) {
            zsInitialized_ = (inflateInit2(&zs_, 15 + 32) == Z_OK);
        }
    }

    ~TarByteSource() {
        if (zsInitialized_) {
            inflateEnd(&zs_);
        }
    }

    bool IsReady() const {
        return !isGzip_ || zsInitialized_;
    }

    bool Read(uint8_t* dst, size_t len, size_t& outRead, std::string& outErrCode, std::string& outErrMsg) {
        outRead = 0;
        if (len == 0) {
            return true;
        }
        if (!isGzip_) {
            size_t got = std::fread(dst, 1, len, fp_);
            if (got < len && std::ferror(fp_) != 0) {
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed reading TAR stream.";
                return false;
            }
            plainOffset_ += got;
            outRead = got;
            return true;
        }

        while (outRead < len) {
            if (zs_.avail_in == 0 && !inputEof_) {
                size_t got = std::fread(inBuf_.data(), 1, inBuf_.size(), fp_);
                if (got == 0) {
                    if (std::ferror(fp_) != 0) {
                        outErrCode = ErrorCode::kIoError;
                        outErrMsg = "Failed reading TAR.GZ file.";
                        return false;
                    }
                    inputEof_ = true;
                } else {
                    zs_.next_in = inBuf_.data();
                    zs_.avail_in = static_cast<uInt>(got);
                }
            }

            if (streamEnded_) {
                if (zs_.avail_in == 0 && inputEof_) {
                    break;
                }
                if (zs_.avail_in > 0) {
                    if (inflateReset(&zs_) != Z_OK) {
                        outErrCode = ErrorCode::kCorruptArchive;
                        outErrMsg = "Failed resetting gzip stream for concatenated member.";
                        return false;
                    }
                    streamEnded_ = false;
                } else {
                    continue;
                }
            }

            if (zs_.avail_in == 0 && inputEof_) {
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "Truncated gzip stream in TAR.GZ archive.";
                return false;
            }

            zs_.next_out = dst + outRead;
            zs_.avail_out = static_cast<uInt>(len - outRead);
            int zRet = inflate(&zs_, Z_NO_FLUSH);
            size_t produced = (len - outRead) - static_cast<size_t>(zs_.avail_out);
            outRead += produced;

            if (zRet == Z_STREAM_END) {
                streamEnded_ = true;
            } else if (zRet != Z_OK && zRet != Z_BUF_ERROR) {
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "Corrupted gzip data in TAR.GZ archive.";
                return false;
            }
        }
        return true;
    }

    bool Skip(uint64_t count, std::string& outErrCode, std::string& outErrMsg) {
        if (count == 0) {
            return true;
        }
        if (!isGzip_) {
            if (count > fileSize_ - plainOffset_) {
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "TAR entry extends beyond EOF.";
                return false;
            }
            plainOffset_ += count;
            if (!SeekFile64(fp_, plainOffset_, SEEK_SET)) {
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed seeking past TAR entry.";
                return false;
            }
            return true;
        }

        std::vector<uint8_t> scratch(kChunkSize);
        uint64_t remaining = count;
        while (remaining > 0) {
            size_t toRead = static_cast<size_t>(std::min<uint64_t>(remaining, scratch.size()));
            size_t got = 0;
            if (!Read(scratch.data(), toRead, got, outErrCode, outErrMsg)) {
                return false;
            }
            if (got != toRead) {
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "Truncated TAR.GZ entry payload.";
                return false;
            }
            remaining -= got;
        }
        return true;
    }

private:
    FILE* fp_ = nullptr;
    uint64_t fileSize_ = 0;
    bool isGzip_ = false;
    uint64_t plainOffset_ = 0;
    z_stream zs_{};
    bool zsInitialized_ = false;
    bool inputEof_ = false;
    bool streamEnded_ = false;
    std::vector<uint8_t> inBuf_;
};

void ParsePaxRecords(
    const std::string& data,
    std::string& paxPath,
    bool& hasPaxSize,
    uint64_t& paxSize,
    bool& hasPaxMtime,
    int64_t& paxMtimeMs) {
    size_t pos = 0;
    while (pos < data.size()) {
        size_t spacePos = data.find(' ', pos);
        if (spacePos == std::string::npos) {
            break;
        }
        size_t recLen = 0;
        try {
            recLen = static_cast<size_t>(std::stoull(data.substr(pos, spacePos - pos)));
        } catch (...) {
            break;
        }
        if (recLen == 0 || pos + recLen > data.size()) {
            break;
        }
        std::string line = data.substr(spacePos + 1, pos + recLen - (spacePos + 1));
        if (!line.empty() && line.back() == '\n') {
            line.pop_back();
        }
        size_t eqPos = line.find('=');
        if (eqPos != std::string::npos) {
            std::string key = line.substr(0, eqPos);
            std::string val = line.substr(eqPos + 1);
            if (key == "path") {
                paxPath = val;
            } else if (key == "size") {
                try {
                    paxSize = std::stoull(val);
                    hasPaxSize = true;
                } catch (...) {
                }
            } else if (key == "mtime") {
                try {
                    double mtimeSec = std::stod(val);
                    paxMtimeMs = static_cast<int64_t>(mtimeSec * 1000.0);
                    hasPaxMtime = true;
                } catch (...) {
                }
            }
        }
        pos += recLen;
    }
}

enum class TarVisitAction {
    kSkip,
    kExtractToPath,
    kAbort
};

struct TarVisitDecision {
    TarVisitAction action = TarVisitAction::kSkip;
    fs::path destPath;
    bool countProcessed = false;
};

template <typename Callback>
bool IterateTarArchive(
    const std::string& archivePath,
    bool isGzip,
    Callback&& onEntry,
    std::string& outErrCode,
    std::string& outErrMsg) {
    FILE* fp = OpenFileUtf8(archivePath, "rb");
    if (fp == nullptr) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Cannot open TAR archive.";
        return false;
    }
    FileGuard guard(fp);
    uint64_t fileSize = 0;
    if (!GetFileSize64(fp, fileSize)) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Cannot determine TAR archive size.";
        return false;
    }

    TarByteSource source(fp, fileSize, isGzip);
    if (!source.IsReady()) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed initializing TAR stream reader.";
        return false;
    }

    uint8_t hdr[512]{};
    std::string pendingLongName;
    std::string paxPath;
    bool hasPaxSize = false;
    uint64_t paxSize = 0;
    bool hasPaxMtime = false;
    int64_t paxMtimeMs = 0;
    int32_t nextIndex = 0;

    auto readExactFromSource = [&](uint8_t* dst, size_t len) -> bool {
        size_t got = 0;
        if (!source.Read(dst, len, got, outErrCode, outErrMsg)) {
            return false;
        }
        if (got != len) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Truncated TAR stream.";
            return false;
        }
        return true;
    };

    while (true) {
        size_t hdrRead = 0;
        if (!source.Read(hdr, 512, hdrRead, outErrCode, outErrMsg)) {
            return false;
        }
        if (hdrRead == 0) {
            break;
        }
        if (hdrRead < 512) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Truncated TAR header block.";
            return false;
        }
        if (IsAllZeroBlock(hdr, 512)) {
            break;
        }
        if (!IsValidTarHeader(hdr)) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Invalid TAR header checksum.";
            return false;
        }

        uint64_t entrySize = 0;
        uint64_t entryMtimeSec = 0;
        if (!ParseTarNumericField(hdr + 124, 12, entrySize) ||
            !ParseTarNumericField(hdr + 136, 12, entryMtimeSec)) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Invalid TAR size or mtime field.";
            return false;
        }

        uint8_t typeFlag = hdr[156];
        uint64_t padBytes = (512ULL - (entrySize % 512ULL)) % 512ULL;

        if (typeFlag == 'L' || typeFlag == 'x') {
            if (entrySize > 16ULL * 1024ULL * 1024ULL) {
                outErrCode = ErrorCode::kCorruptArchive;
                outErrMsg = "TAR metadata header exceeds safe size limit.";
                return false;
            }
            std::string metaData(static_cast<size_t>(entrySize), '\0');
            if (entrySize > 0 &&
                !readExactFromSource(reinterpret_cast<uint8_t*>(metaData.data()), metaData.size())) {
                return false;
            }
            if (!source.Skip(padBytes, outErrCode, outErrMsg)) {
                return false;
            }
            if (typeFlag == 'L') {
                while (!metaData.empty() && metaData.back() == '\0') {
                    metaData.pop_back();
                }
                pendingLongName = std::move(metaData);
            } else {
                ParsePaxRecords(metaData, paxPath, hasPaxSize, paxSize, hasPaxMtime, paxMtimeMs);
            }
            continue;
        }

        if (typeFlag == 'K' || typeFlag == 'g') {
            if (!source.Skip(entrySize + padBytes, outErrCode, outErrMsg)) {
                return false;
            }
            continue;
        }

        std::string rawName;
        if (!paxPath.empty()) {
            rawName = paxPath;
        } else if (!pendingLongName.empty()) {
            rawName = pendingLongName;
        } else {
            std::string shortName = ExtractTarFixedString(hdr + 0, 100);
            std::string prefix;
            if (std::memcmp(hdr + 257, "ustar", 5) == 0) {
                prefix = ExtractTarFixedString(hdr + 345, 155);
            }
            rawName = prefix.empty() ? shortName : (prefix + "/" + shortName);
        }

        if (hasPaxSize) {
            entrySize = paxSize;
            padBytes = (512ULL - (entrySize % 512ULL)) % 512ULL;
        }
        int64_t mtimeMs = hasPaxMtime ? paxMtimeMs : static_cast<int64_t>(entryMtimeSec) * 1000;

        pendingLongName.clear();
        paxPath.clear();
        hasPaxSize = false;
        paxSize = 0;
        hasPaxMtime = false;
        paxMtimeMs = 0;

        bool isRegularFile = (typeFlag == '0' || typeFlag == '\0');
        bool isDirectory = (typeFlag == '5');
        if (typeFlag == '\0' && !rawName.empty() && rawName.back() == '/') {
            isRegularFile = false;
            isDirectory = true;
        }

        if (!isRegularFile && !isDirectory) {
            if (!source.Skip(entrySize + padBytes, outErrCode, outErrMsg)) {
                return false;
            }
            continue;
        }

        ArchiveEntryInfo info;
        info.index = nextIndex++;
        info.rawName = std::move(rawName);
        info.isUtf8 = true;
        info.isDirectory = isDirectory;
        info.uncompressedSize = isDirectory ? 0 : entrySize;
        info.compressedSize = info.uncompressedSize;
        info.modifiedTimeMs = mtimeMs;
        info.crc32 = 0;
        info.method = isGzip ? "Gzip+Tar" : "Tar";
        info.isEncrypted = false;

        TarVisitDecision decision = onEntry(info, outErrCode, outErrMsg);
        if (decision.action == TarVisitAction::kAbort) {
            return false;
        }

        if (decision.action == TarVisitAction::kExtractToPath && !isDirectory) {
            if (!EnsureParentDirExists(decision.destPath, outErrMsg)) {
                outErrCode = ErrorCode::kIoError;
                return false;
            }
            FILE* outFp = OpenFileUtf8(PathToUtf8(decision.destPath), "wb");
            if (outFp == nullptr) {
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed creating TAR extracted file: " + PathToUtf8(decision.destPath);
                return false;
            }
            FileGuard outGuard(outFp);
            auto closeAndRemoveOut = [&]() {
                if (outGuard.handle != nullptr) {
                    std::fclose(outGuard.Release());
                }
                RemoveFileQuietly(decision.destPath);
            };

            std::vector<uint8_t> buf(kChunkSize);
            uint64_t remaining = entrySize;
            while (remaining > 0) {
                size_t toRead = static_cast<size_t>(std::min<uint64_t>(remaining, buf.size()));
                if (!readExactFromSource(buf.data(), toRead)) {
                    closeAndRemoveOut();
                    return false;
                }
                if (!WriteExact(outFp, buf.data(), toRead)) {
                    closeAndRemoveOut();
                    outErrCode = ErrorCode::kIoError;
                    outErrMsg = "Failed writing TAR extracted file.";
                    return false;
                }
                remaining -= toRead;
            }
            if (std::fflush(outFp) != 0) {
                closeAndRemoveOut();
                outErrCode = ErrorCode::kIoError;
                outErrMsg = "Failed flushing TAR extracted file.";
                return false;
            }
            if (!source.Skip(padBytes, outErrCode, outErrMsg)) {
                return false;
            }
        } else {
            if (!source.Skip(entrySize + padBytes, outErrCode, outErrMsg)) {
                return false;
            }
        }
    }

    return true;
}

ArchiveListResult ListTarLikeArchive(const std::string& archivePath, bool isGzip) {
    const std::string formatName = isGzip ? "tar.gz" : "tar";
    uint64_t archiveFileSize = 0;
    {
        FILE* fp = OpenFileUtf8(archivePath, "rb");
        if (fp == nullptr) {
            return MakeListError(formatName, ErrorCode::kIoError, "Cannot open archive.");
        }
        FileGuard guard(fp);
        if (!GetFileSize64(fp, archiveFileSize)) {
            return MakeListError(formatName, ErrorCode::kIoError, "Cannot read archive size.");
        }
    }

    ArchiveListResult result;
    result.ok = true;
    result.format = formatName;

    std::string errCode;
    std::string errMsg;
    bool ok = IterateTarArchive(
        archivePath,
        isGzip,
        [&](const ArchiveEntryInfo& info, std::string&, std::string&) {
            result.entries.push_back(info);
            result.totalUncompressedSize += info.uncompressedSize;
            return TarVisitDecision{TarVisitAction::kSkip, {}, false};
        },
        errCode,
        errMsg);

    if (!ok) {
        return MakeListError(formatName, errCode, errMsg);
    }

    result.totalEntries = static_cast<int32_t>(result.entries.size());
    result.totalCompressedSize = isGzip ? archiveFileSize : result.totalUncompressedSize;
    return result;
}

ArchiveOpResult ExtractTarLikeAll(
    const std::string& archivePath,
    const std::string& destDir,
    bool isGzip) {
    if (destDir.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Destination directory cannot be empty.");
    }
    std::string errMsg;
    const fs::path destRoot = PathFromUtf8(destDir);
    if (!EnsureDirExists(destRoot, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }

    ArchiveOpResult res;
    res.ok = true;
    std::string errCode;

    bool ok = IterateTarArchive(
        archivePath,
        isGzip,
        [&](const ArchiveEntryInfo& info, std::string& cbErrCode, std::string& cbErrMsg) -> TarVisitDecision {
            if (info.isDirectory && IsDotOnlyPath(info.rawName)) {
                return {TarVisitAction::kSkip, {}, false};
            }
            std::string safeRel;
            if (!SanitizeRelativePath(info.rawName, safeRel)) {
                cbErrCode = ErrorCode::kPathTraversal;
                cbErrMsg = "Unsafe path detected in TAR archive: " + info.rawName;
                return {TarVisitAction::kAbort, {}, false};
            }
            fs::path targetPath = destRoot / PathFromUtf8(safeRel);
            if (info.isDirectory) {
                if (!EnsureDirExists(targetPath, cbErrMsg)) {
                    cbErrCode = ErrorCode::kIoError;
                    return {TarVisitAction::kAbort, {}, false};
                }
                return {TarVisitAction::kSkip, {}, false};
            }
            res.processedFiles += 1;
            res.totalBytes += info.uncompressedSize;
            return {TarVisitAction::kExtractToPath, targetPath, true};
        },
        errCode,
        errMsg);

    if (!ok) {
        return MakeOpError(errCode, errMsg);
    }
    return res;
}

ArchiveOpResult ExtractTarLikeEntry(
    const std::string& archivePath,
    int32_t entryIndex,
    const std::string& destFilePath,
    bool isGzip) {
    if (entryIndex < 0 || destFilePath.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Invalid entry index or destination path.");
    }

    ArchiveOpResult res;
    res.ok = true;
    bool found = false;
    std::string errCode;
    std::string errMsg;

    bool ok = IterateTarArchive(
        archivePath,
        isGzip,
        [&](const ArchiveEntryInfo& info, std::string& cbErrCode, std::string& cbErrMsg) -> TarVisitDecision {
            if (info.index != entryIndex) {
                return {TarVisitAction::kSkip, {}, false};
            }
            found = true;
            fs::path targetPath = PathFromUtf8(destFilePath);
            if (info.isDirectory) {
                if (!EnsureDirExists(targetPath, cbErrMsg)) {
                    cbErrCode = ErrorCode::kIoError;
                    return {TarVisitAction::kAbort, {}, false};
                }
                return {TarVisitAction::kSkip, {}, false};
            }
            res.processedFiles = 1;
            res.totalBytes = info.uncompressedSize;
            return {TarVisitAction::kExtractToPath, targetPath, true};
        },
        errCode,
        errMsg);

    if (!ok) {
        return MakeOpError(errCode, errMsg);
    }
    if (!found) {
        return MakeOpError(ErrorCode::kInvalidArgs, "TAR entry index out of range.");
    }
    return res;
}

ArchiveOpResult ExtractTarLikeEntries(
    const std::string& archivePath,
    const std::vector<int32_t>& entryIndices,
    const std::string& destDir,
    bool preservePaths,
    bool isGzip) {
    if (destDir.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Destination directory cannot be empty.");
    }
    std::unordered_set<int32_t> targetSet;
    for (int32_t idx : entryIndices) {
        if (idx < 0) {
            return MakeOpError(ErrorCode::kInvalidArgs, "Negative entry index.");
        }
        targetSet.insert(idx);
    }

    std::string errMsg;
    const fs::path destRoot = PathFromUtf8(destDir);
    if (!EnsureDirExists(destRoot, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }

    ArchiveOpResult res;
    res.ok = true;
    std::unordered_set<int32_t> foundSet;
    std::string errCode;

    bool ok = IterateTarArchive(
        archivePath,
        isGzip,
        [&](const ArchiveEntryInfo& info, std::string& cbErrCode, std::string& cbErrMsg) -> TarVisitDecision {
            if (targetSet.find(info.index) == targetSet.end()) {
                return {TarVisitAction::kSkip, {}, false};
            }
            foundSet.insert(info.index);
            if (info.isDirectory && IsDotOnlyPath(info.rawName)) {
                return {TarVisitAction::kSkip, {}, false};
            }
            std::string safeRel;
            if (!SanitizeRelativePath(info.rawName, safeRel)) {
                cbErrCode = ErrorCode::kPathTraversal;
                cbErrMsg = "Unsafe path detected in TAR archive: " + info.rawName;
                return {TarVisitAction::kAbort, {}, false};
            }
            if (info.isDirectory) {
                if (preservePaths) {
                    if (!EnsureDirExists(destRoot / PathFromUtf8(safeRel), cbErrMsg)) {
                        cbErrCode = ErrorCode::kIoError;
                        return {TarVisitAction::kAbort, {}, false};
                    }
                }
                return {TarVisitAction::kSkip, {}, false};
            }
            std::string targetRel = preservePaths ? safeRel : BasenameOfSafePath(safeRel);
            if (targetRel.empty()) {
                return {TarVisitAction::kSkip, {}, false};
            }
            res.processedFiles += 1;
            res.totalBytes += info.uncompressedSize;
            return {TarVisitAction::kExtractToPath, destRoot / PathFromUtf8(targetRel), true};
        },
        errCode,
        errMsg);

    if (!ok) {
        return MakeOpError(errCode, errMsg);
    }
    if (foundSet.size() != targetSet.size()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "One or more TAR entry indices out of range.");
    }
    return res;
}

// ============================================================================
// TAR & TAR.GZ Writer
// ============================================================================

void WriteTarNumericField(uint8_t* dst, size_t width, uint64_t value) {
    uint64_t maxOctal = 1ULL << ((width - 1) * 3);
    if (value < maxOctal) {
        std::memset(dst, '0', width - 1);
        dst[width - 1] = '\0';
        size_t pos = width - 1;
        uint64_t tmp = value;
        while (pos > 0 && tmp > 0) {
            --pos;
            dst[pos] = static_cast<uint8_t>('0' + (tmp & 7ULL));
            tmp >>= 3;
        }
    } else {
        std::memset(dst, 0, width);
        dst[0] = 0x80u;
        uint64_t tmp = value;
        for (size_t idx = width; idx > 1; --idx) {
            dst[idx - 1] = static_cast<uint8_t>(tmp & 0xFFu);
            tmp >>= 8;
        }
    }
}

void FinalizeTarChecksum(uint8_t hdr[512]) {
    std::memset(hdr + 148, ' ', 8);
    uint32_t sum = 0;
    for (size_t idx = 0; idx < 512; ++idx) {
        sum += hdr[idx];
    }
    std::memset(hdr + 148, '0', 6);
    hdr[154] = '\0';
    hdr[155] = ' ';
    size_t pos = 6;
    uint32_t tmp = sum;
    while (pos > 0 && tmp > 0) {
        --pos;
        hdr[148 + pos] = static_cast<uint8_t>('0' + (tmp & 7u));
        tmp >>= 3;
    }
}

template <typename SinkFn>
bool WriteTarHeaderBlock(
    const std::string& name,
    uint8_t typeFlag,
    uint64_t fileSize,
    int64_t mtimeSec,
    uint32_t modeBits,
    SinkFn&& sinkWrite) {
    uint8_t hdr[512]{};
    size_t copyLen = std::min<size_t>(name.size(), 100);
    std::memcpy(hdr + 0, name.data(), copyLen);

    WriteTarNumericField(hdr + 100, 8, modeBits);
    WriteTarNumericField(hdr + 108, 8, 0);
    WriteTarNumericField(hdr + 116, 8, 0);
    WriteTarNumericField(hdr + 124, 12, fileSize);
    WriteTarNumericField(hdr + 136, 12, mtimeSec > 0 ? static_cast<uint64_t>(mtimeSec) : 0ULL);
    hdr[156] = typeFlag;

    std::memcpy(hdr + 257, "ustar\0", 6);
    std::memcpy(hdr + 263, "00", 2);
    std::memcpy(hdr + 265, "root", 4);
    std::memcpy(hdr + 297, "root", 4);

    FinalizeTarChecksum(hdr);
    return sinkWrite(hdr, 512);
}

ArchiveOpResult CompressTarLike(
    const std::vector<std::string>& sourcePaths,
    const std::string& outputArchivePath,
    bool useGzip,
    int32_t level) {
    std::vector<SourceItem> items;
    std::string errCode;
    std::string errMsg;
    if (!CollectSourceItems(sourcePaths, items, errCode, errMsg)) {
        return MakeOpError(errCode, errMsg);
    }

    const fs::path outPath = PathFromUtf8(outputArchivePath);
    if (!EnsureParentDirExists(outPath, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }

    FILE* outFp = OpenFileUtf8(outputArchivePath, "wb");
    if (outFp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot create output TAR archive.");
    }
    FileGuard outGuard(outFp);

    z_stream zs{};
    bool zsActive = false;
    std::vector<uint8_t> gzOutBuf(kChunkSize);
    int32_t effectiveLevel = std::clamp(level, 1, 9);
    if (useGzip) {
        if (deflateInit2(&zs, effectiveLevel, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
            if (outGuard.handle != nullptr) {
                std::fclose(outGuard.Release());
            }
            RemoveFileQuietly(outPath);
            return MakeOpError(ErrorCode::kIoError, "Failed initializing gzip compressor.");
        }
        zsActive = true;
    }
    DeflateGuard defGuard(zsActive ? &zs : nullptr);

    auto sinkWrite = [&](const uint8_t* data, size_t len) -> bool {
        if (len == 0) {
            return true;
        }
        if (!useGzip) {
            return WriteExact(outFp, data, len);
        }
        zs.next_in = const_cast<Bytef*>(data);
        zs.avail_in = static_cast<uInt>(len);
        while (zs.avail_in > 0) {
            zs.next_out = gzOutBuf.data();
            zs.avail_out = static_cast<uInt>(gzOutBuf.size());
            if (deflate(&zs, Z_NO_FLUSH) == Z_STREAM_ERROR) {
                return false;
            }
            size_t produced = gzOutBuf.size() - static_cast<size_t>(zs.avail_out);
            if (produced > 0 && !WriteExact(outFp, gzOutBuf.data(), produced)) {
                return false;
            }
        }
        return true;
    };

    auto failAndCleanup = [&](const std::string& code, const std::string& msg) {
        if (zsActive) {
            deflateEnd(&zs);
            defGuard.stream = nullptr;
        }
        if (outGuard.handle != nullptr) {
            std::fclose(outGuard.Release());
        }
        RemoveFileQuietly(outPath);
        return MakeOpError(code, msg);
    };

    uint8_t zeroPad[512]{};
    std::vector<uint8_t> fileBuf(kChunkSize);
    int32_t processedFiles = 0;
    uint64_t totalBytes = 0;

    for (const auto& item : items) {
        if (item.archivePath.size() > 100) {
            uint64_t longLen = static_cast<uint64_t>(item.archivePath.size()) + 1ULL;
            if (!WriteTarHeaderBlock("././@LongLink", 'L', longLen, 0, 0644u, sinkWrite)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR LongName header.");
            }
            if (!sinkWrite(reinterpret_cast<const uint8_t*>(item.archivePath.data()), item.archivePath.size()) ||
                !sinkWrite(zeroPad, 1)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR LongName payload.");
            }
            uint64_t padLen = (512ULL - (longLen % 512ULL)) % 512ULL;
            if (padLen > 0 && !sinkWrite(zeroPad, static_cast<size_t>(padLen))) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR LongName padding.");
            }
        }

        if (item.isDirectory) {
            if (!WriteTarHeaderBlock(item.archivePath, '5', 0, item.mtimeSec, 0755u, sinkWrite)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR directory header.");
            }
            continue;
        }

        if (!WriteTarHeaderBlock(item.archivePath, '0', item.fileSize, item.mtimeSec, 0644u, sinkWrite)) {
            return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR file header.");
        }

        FILE* srcFp = OpenFileUtf8(PathToUtf8(item.diskPath), "rb");
        if (srcFp == nullptr) {
            return failAndCleanup(ErrorCode::kIoError, "Cannot open source file: " + PathToUtf8(item.diskPath));
        }
        FileGuard srcGuard(srcFp);

        uint64_t remaining = item.fileSize;
        while (remaining > 0) {
            size_t toRead = static_cast<size_t>(std::min<uint64_t>(remaining, fileBuf.size()));
            if (!ReadExact(srcFp, fileBuf.data(), toRead)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed reading source file during TAR write.");
            }
            if (!sinkWrite(fileBuf.data(), toRead)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR file data.");
            }
            remaining -= toRead;
        }

        uint64_t padLen = (512ULL - (item.fileSize % 512ULL)) % 512ULL;
        if (padLen > 0 && !sinkWrite(zeroPad, static_cast<size_t>(padLen))) {
            return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR file padding.");
        }

        processedFiles += 1;
        totalBytes += item.fileSize;
    }

    if (!sinkWrite(zeroPad, 512) || !sinkWrite(zeroPad, 512)) {
        return failAndCleanup(ErrorCode::kIoError, "Failed writing TAR EOF blocks.");
    }

    if (useGzip) {
        zs.next_in = Z_NULL;
        zs.avail_in = 0;
        while (true) {
            zs.next_out = gzOutBuf.data();
            zs.avail_out = static_cast<uInt>(gzOutBuf.size());
            int zRet = deflate(&zs, Z_FINISH);
            if (zRet == Z_STREAM_ERROR) {
                return failAndCleanup(ErrorCode::kIoError, "Failed finalizing gzip stream.");
            }
            size_t produced = gzOutBuf.size() - static_cast<size_t>(zs.avail_out);
            if (produced > 0 && !WriteExact(outFp, gzOutBuf.data(), produced)) {
                return failAndCleanup(ErrorCode::kIoError, "Failed writing gzip trailer.");
            }
            if (zRet == Z_STREAM_END) {
                break;
            }
        }
    }

    if (std::fflush(outFp) != 0) {
        return failAndCleanup(ErrorCode::kIoError, "Failed flushing TAR archive.");
    }

    ArchiveOpResult res;
    res.ok = true;
    res.processedFiles = processedFiles;
    res.totalBytes = totalBytes;
    return res;
}

// ============================================================================
// Single-File GZ Engine
// ============================================================================

struct GzipMeta {
    std::string innerName;
    uint64_t compressedSize = 0;
    uint64_t uncompressedSize = 0;
    uint32_t crc32 = 0;
    int64_t modifiedTimeMs = 0;
};

std::string DefaultGzInnerName(const std::string& archivePath) {
    std::string base = PathToUtf8(PathFromUtf8(archivePath).filename());
    if (EndsWithIgnoreCase(base, ".gz") && base.size() > 3) {
        base.resize(base.size() - 3);
    }
    if (base.empty()) {
        base = "content";
    }
    return base;
}

bool ReadGzipMetadata(
    const std::string& archivePath,
    GzipMeta& outMeta,
    std::string& outErrCode,
    std::string& outErrMsg) {
    FILE* fp = OpenFileUtf8(archivePath, "rb");
    if (fp == nullptr) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Cannot open GZ archive.";
        return false;
    }
    FileGuard guard(fp);
    uint64_t fileSize = 0;
    if (!GetFileSize64(fp, fileSize)) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Cannot determine GZ file size.";
        return false;
    }
    if (fileSize < 18) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "File is too small to be a valid GZ archive.";
        return false;
    }

    uint8_t fixedHdr[10]{};
    if (!ReadExact(fp, fixedHdr, 10)) {
        outErrCode = ErrorCode::kIoError;
        outErrMsg = "Failed reading GZ header.";
        return false;
    }
    if (fixedHdr[0] != 0x1Fu || fixedHdr[1] != 0x8Bu || fixedHdr[2] != 0x08u) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "Invalid GZ magic header.";
        return false;
    }

    uint8_t flg = fixedHdr[3];
    uint32_t mtimeSec = ReadU32LE(fixedHdr + 4);
    outMeta.compressedSize = fileSize;
    outMeta.modifiedTimeMs = static_cast<int64_t>(mtimeSec) * 1000;

    auto readByte = [&](uint8_t& outByte) -> bool {
        return std::fread(&outByte, 1, 1, fp) == 1;
    };

    if ((flg & 0x04u) != 0u) {
        uint8_t xlenBuf[2]{};
        if (!ReadExact(fp, xlenBuf, 2)) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Truncated GZ FEXTRA length.";
            return false;
        }
        uint16_t xlen = ReadU16LE(xlenBuf);
        int64_t curPos = TellFile64(fp);
        if (curPos < 0 || static_cast<uint64_t>(curPos) + xlen + 8 > fileSize ||
            !SeekFile64(fp, static_cast<uint64_t>(curPos) + xlen, SEEK_SET)) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Truncated GZ FEXTRA data.";
            return false;
        }
    }

    if ((flg & 0x08u) != 0u) {
        std::string fName;
        uint8_t ch = 0;
        while (readByte(ch)) {
            if (ch == 0) {
                break;
            }
            if (fName.size() < 4096) {
                fName.push_back(static_cast<char>(ch));
            }
        }
        outMeta.innerName = fName;
    }

    if ((flg & 0x10u) != 0u) {
        uint8_t ch = 0;
        while (readByte(ch)) {
            if (ch == 0) {
                break;
            }
        }
    }

    if ((flg & 0x02u) != 0u) {
        uint8_t hcrc[2]{};
        if (!ReadExact(fp, hcrc, 2)) {
            outErrCode = ErrorCode::kCorruptArchive;
            outErrMsg = "Truncated GZ header CRC.";
            return false;
        }
    }

    if (outMeta.innerName.empty()) {
        outMeta.innerName = DefaultGzInnerName(archivePath);
    }

    uint8_t trailer[8]{};
    if (!SeekFile64(fp, fileSize - 8, SEEK_SET) || !ReadExact(fp, trailer, 8)) {
        outErrCode = ErrorCode::kCorruptArchive;
        outErrMsg = "Failed reading GZ trailer.";
        return false;
    }
    outMeta.crc32 = ReadU32LE(trailer + 0);
    outMeta.uncompressedSize = ReadU32LE(trailer + 4);
    return true;
}

ArchiveListResult ListGzArchive(const std::string& archivePath) {
    GzipMeta meta;
    std::string errCode;
    std::string errMsg;
    if (!ReadGzipMetadata(archivePath, meta, errCode, errMsg)) {
        return MakeListError("gz", errCode, errMsg);
    }

    ArchiveEntryInfo entry;
    entry.index = 0;
    entry.rawName = meta.innerName;
    entry.isUtf8 = true;
    entry.isDirectory = false;
    entry.compressedSize = meta.compressedSize;
    entry.uncompressedSize = meta.uncompressedSize;
    entry.modifiedTimeMs = meta.modifiedTimeMs;
    entry.crc32 = meta.crc32;
    entry.method = "Gzip";
    entry.isEncrypted = false;

    ArchiveListResult result;
    result.ok = true;
    result.format = "gz";
    result.totalEntries = 1;
    result.totalCompressedSize = meta.compressedSize;
    result.totalUncompressedSize = meta.uncompressedSize;
    result.entries.push_back(std::move(entry));
    return result;
}

ArchiveOpResult ExtractGzToFile(const std::string& archivePath, const fs::path& destFilePath) {
    FILE* fp = OpenFileUtf8(archivePath, "rb");
    if (fp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot open GZ archive.");
    }
    FileGuard inGuard(fp);

    std::string dirErr;
    if (!EnsureParentDirExists(destFilePath, dirErr)) {
        return MakeOpError(ErrorCode::kIoError, dirErr);
    }

    FILE* outFp = OpenFileUtf8(PathToUtf8(destFilePath), "wb");
    if (outFp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot create output file: " + PathToUtf8(destFilePath));
    }
    FileGuard outGuard(outFp);

    auto closeAndRemoveOut = [&]() {
        if (outGuard.handle != nullptr) {
            std::fclose(outGuard.Release());
        }
        RemoveFileQuietly(destFilePath);
    };

    z_stream zs{};
    if (inflateInit2(&zs, 15 + 32) != Z_OK) {
        closeAndRemoveOut();
        return MakeOpError(ErrorCode::kIoError, "Failed initializing zlib gzip inflate.");
    }
    InflateGuard infGuard(&zs);

    std::vector<uint8_t> inBuf(kChunkSize);
    std::vector<uint8_t> outBuf(kChunkSize);
    uint64_t totalWritten = 0;
    bool inputEof = false;
    bool streamEnded = false;

    while (true) {
        if (zs.avail_in == 0 && !inputEof) {
            size_t got = std::fread(inBuf.data(), 1, inBuf.size(), fp);
            if (got == 0) {
                if (std::ferror(fp) != 0) {
                    closeAndRemoveOut();
                    return MakeOpError(ErrorCode::kIoError, "Failed reading GZ archive.");
                }
                inputEof = true;
            } else {
                zs.next_in = inBuf.data();
                zs.avail_in = static_cast<uInt>(got);
            }
        }

        if (streamEnded) {
            if (zs.avail_in == 0 && inputEof) {
                break;
            }
            if (zs.avail_in > 0) {
                if (inflateReset(&zs) != Z_OK) {
                    closeAndRemoveOut();
                    return MakeOpError(ErrorCode::kCorruptArchive, "Failed resetting multi-member GZ stream.");
                }
                streamEnded = false;
            } else {
                continue;
            }
        }

        if (zs.avail_in == 0 && inputEof) {
            closeAndRemoveOut();
            return MakeOpError(ErrorCode::kCorruptArchive, "Truncated GZ archive.");
        }

        zs.next_out = outBuf.data();
        zs.avail_out = static_cast<uInt>(outBuf.size());
        int zRet = inflate(&zs, Z_NO_FLUSH);
        size_t produced = outBuf.size() - static_cast<size_t>(zs.avail_out);
        if (produced > 0) {
            if (!WriteExact(outFp, outBuf.data(), produced)) {
                closeAndRemoveOut();
                return MakeOpError(ErrorCode::kIoError, "Failed writing GZ extracted data.");
            }
            totalWritten += produced;
        }

        if (zRet == Z_STREAM_END) {
            streamEnded = true;
        } else if (zRet != Z_OK && zRet != Z_BUF_ERROR) {
            closeAndRemoveOut();
            return MakeOpError(ErrorCode::kCorruptArchive, "Corrupted GZ stream.");
        }
    }

    if (std::fflush(outFp) != 0) {
        closeAndRemoveOut();
        return MakeOpError(ErrorCode::kIoError, "Failed flushing GZ output.");
    }

    ArchiveOpResult res;
    res.ok = true;
    res.processedFiles = 1;
    res.totalBytes = totalWritten;
    return res;
}

ArchiveOpResult ExtractGzAllOrSelected(
    const std::string& archivePath,
    const std::string& destDir,
    bool preservePaths) {
    if (destDir.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Destination directory cannot be empty.");
    }
    GzipMeta meta;
    std::string errCode;
    std::string errMsg;
    if (!ReadGzipMetadata(archivePath, meta, errCode, errMsg)) {
        return MakeOpError(errCode, errMsg);
    }

    std::string safeRel;
    if (!SanitizeRelativePath(meta.innerName, safeRel)) {
        return MakeOpError(
            ErrorCode::kPathTraversal,
            "Unsafe FNAME path detected in GZ header: " + meta.innerName);
    }

    std::string targetRel = preservePaths ? safeRel : BasenameOfSafePath(safeRel);
    fs::path destRoot = PathFromUtf8(destDir);
    if (!EnsureDirExists(destRoot, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }
    return ExtractGzToFile(archivePath, destRoot / PathFromUtf8(targetRel));
}

ArchiveOpResult CompressGzSingle(
    const std::vector<std::string>& sourcePaths,
    const std::string& outputArchivePath,
    int32_t level) {
    if (sourcePaths.size() != 1 || sourcePaths[0].empty() || outputArchivePath.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "GZ format requires exactly one source file.");
    }
    fs::path srcPath = PathFromUtf8(StripTrailingSlashes(sourcePaths[0]));
    std::error_code ec;
    if (!fs::exists(srcPath, ec)) {
        return MakeOpError(ErrorCode::kIoError, "Source file does not exist: " + sourcePaths[0]);
    }
    if (!fs::is_regular_file(srcPath, ec)) {
        return MakeOpError(ErrorCode::kInvalidArgs, "GZ compression supports regular files only.");
    }

    std::string errMsg;
    const fs::path outPath = PathFromUtf8(outputArchivePath);
    if (!EnsureParentDirExists(outPath, errMsg)) {
        return MakeOpError(ErrorCode::kIoError, errMsg);
    }

    FILE* srcFp = OpenFileUtf8(PathToUtf8(srcPath), "rb");
    if (srcFp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot open source file for GZ compression.");
    }
    FileGuard srcGuard(srcFp);

    FILE* outFp = OpenFileUtf8(outputArchivePath, "wb");
    if (outFp == nullptr) {
        return MakeOpError(ErrorCode::kIoError, "Cannot create output GZ archive.");
    }
    FileGuard outGuard(outFp);

    auto closeAndRemoveOut = [&]() {
        if (outGuard.handle != nullptr) {
            std::fclose(outGuard.Release());
        }
        RemoveFileQuietly(outPath);
    };

    z_stream zs{};
    int32_t effectiveLevel = std::clamp(level, 1, 9);
    if (deflateInit2(&zs, effectiveLevel, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        closeAndRemoveOut();
        return MakeOpError(ErrorCode::kIoError, "Failed initializing gzip deflate.");
    }
    DeflateGuard defGuard(&zs);

    std::string baseName = PathToUtf8(srcPath.filename());
    gz_header gzHdr{};
    gzHdr.name = reinterpret_cast<Bytef*>(const_cast<char*>(baseName.c_str()));
    gzHdr.time = static_cast<uLong>(std::max<int64_t>(0, GetPathMtimeSec(srcPath)));
    deflateSetHeader(&zs, &gzHdr);

    std::vector<uint8_t> inBuf(kChunkSize);
    std::vector<uint8_t> outBuf(kChunkSize);
    uint64_t totalRead = 0;

    bool eofReached = false;
    while (!eofReached) {
        size_t got = std::fread(inBuf.data(), 1, inBuf.size(), srcFp);
        if (got < inBuf.size()) {
            if (std::ferror(srcFp) != 0) {
                closeAndRemoveOut();
                return MakeOpError(ErrorCode::kIoError, "Error reading source file.");
            }
            eofReached = true;
        }
        totalRead += got;
        zs.next_in = inBuf.data();
        zs.avail_in = static_cast<uInt>(got);
        int flushMode = eofReached ? Z_FINISH : Z_NO_FLUSH;

        do {
            zs.next_out = outBuf.data();
            zs.avail_out = static_cast<uInt>(outBuf.size());
            int zRet = deflate(&zs, flushMode);
            if (zRet == Z_STREAM_ERROR) {
                closeAndRemoveOut();
                return MakeOpError(ErrorCode::kIoError, "gzip deflate error.");
            }
            size_t produced = outBuf.size() - static_cast<size_t>(zs.avail_out);
            if (produced > 0 && !WriteExact(outFp, outBuf.data(), produced)) {
                closeAndRemoveOut();
                return MakeOpError(ErrorCode::kIoError, "Failed writing GZ output.");
            }
        } while (zs.avail_out == 0);
    }

    if (std::fflush(outFp) != 0) {
        closeAndRemoveOut();
        return MakeOpError(ErrorCode::kIoError, "Failed flushing GZ output.");
    }

    ArchiveOpResult res;
    res.ok = true;
    res.processedFiles = 1;
    res.totalBytes = totalRead;
    return res;
}

} // namespace

// ============================================================================
// Public API
// ============================================================================

bool SanitizeRelativePath(const std::string& raw, std::string& outSafe) {
    outSafe.clear();
    if (raw.empty()) {
        return false;
    }
    if (raw.find('\0') != std::string::npos) {
        return false;
    }
    if (raw.front() == '/' || raw.front() == '\\') {
        return false;
    }
    if (raw.size() >= 2 && std::isalpha(static_cast<unsigned char>(raw[0])) && raw[1] == ':') {
        return false;
    }

    std::string normalized = raw;
    std::replace(normalized.begin(), normalized.end(), '\\', '/');

    std::vector<std::string> segments;
    size_t pos = 0;
    while (pos < normalized.size()) {
        size_t nextSlash = normalized.find('/', pos);
        std::string segment = (nextSlash == std::string::npos)
                                  ? normalized.substr(pos)
                                  : normalized.substr(pos, nextSlash - pos);
        pos = (nextSlash == std::string::npos) ? normalized.size() : (nextSlash + 1);

        if (segment.empty() || segment == ".") {
            continue;
        }
        if (segment == "..") {
            return false;
        }
        if (segment.size() >= 2 && std::isalpha(static_cast<unsigned char>(segment[0])) && segment[1] == ':') {
            return false;
        }
        segments.push_back(std::move(segment));
    }

    if (segments.empty()) {
        return false;
    }

    for (size_t idx = 0; idx < segments.size(); ++idx) {
        if (idx > 0) {
            outSafe.push_back('/');
        }
        outSafe.append(segments[idx]);
    }
    return true;
}

std::string DetectArchiveFormat(const std::string& path) {
    if (path.empty()) {
        return "unknown";
    }
    FILE* fp = OpenFileUtf8(path, "rb");
    if (fp == nullptr) {
        return FormatFromExtension(path);
    }
    FileGuard guard(fp);

    uint8_t headerBuf[512]{};
    size_t bytesRead = std::fread(headerBuf, 1, sizeof(headerBuf), fp);
    if (bytesRead == 0) {
        return FormatFromExtension(path);
    }

    if (bytesRead >= 4 && headerBuf[0] == 'P' && headerBuf[1] == 'K') {
        uint8_t sig2 = headerBuf[2];
        uint8_t sig3 = headerBuf[3];
        if ((sig2 == 0x03 && sig3 == 0x04) ||
            (sig2 == 0x05 && sig3 == 0x06) ||
            (sig2 == 0x01 && sig3 == 0x02) ||
            (sig2 == 0x07 && sig3 == 0x08)) {
            return "zip";
        }
    }

    if (bytesRead >= 2 && headerBuf[0] == 0x1Fu && headerBuf[1] == 0x8Bu) {
        if (!SeekFile64(fp, 0, SEEK_SET)) {
            return FormatFromExtension(path);
        }
        z_stream zs{};
        if (inflateInit2(&zs, 15 + 32) == Z_OK) {
            InflateGuard infGuard(&zs);
            uint8_t inBuf[4096]{};
            uint8_t outBuf[1024]{};
            size_t totalInflated = 0;
            bool done = false;
            while (!done && totalInflated < sizeof(outBuf)) {
                if (zs.avail_in == 0) {
                    size_t got = std::fread(inBuf, 1, sizeof(inBuf), fp);
                    if (got == 0) {
                        break;
                    }
                    zs.next_in = inBuf;
                    zs.avail_in = static_cast<uInt>(got);
                }
                zs.next_out = outBuf + totalInflated;
                zs.avail_out = static_cast<uInt>(sizeof(outBuf) - totalInflated);
                int zRet = inflate(&zs, Z_NO_FLUSH);
                totalInflated = sizeof(outBuf) - static_cast<size_t>(zs.avail_out);
                if (zRet == Z_STREAM_END || (zRet != Z_OK && zRet != Z_BUF_ERROR)) {
                    done = true;
                }
            }
            if (totalInflated >= 512) {
                if (IsValidTarHeader(outBuf)) {
                    return "tar.gz";
                }
                if (IsAllZeroBlock(outBuf, 512) &&
                    (EndsWithIgnoreCase(path, ".tar.gz") || EndsWithIgnoreCase(path, ".tgz"))) {
                    return "tar.gz";
                }
            }
        }
        return "gz";
    }

    if (bytesRead == 512 && IsValidTarHeader(headerBuf)) {
        return "tar";
    }

    return FormatFromExtension(path);
}

ArchiveListResult ListArchive(const std::string& archivePath) {
    if (archivePath.empty()) {
        return MakeListError("unknown", ErrorCode::kInvalidArgs, "Archive path cannot be empty.");
    }
    std::error_code ec;
    if (!fs::exists(PathFromUtf8(archivePath), ec)) {
        return MakeListError("unknown", ErrorCode::kIoError, "Archive file does not exist.");
    }

    const std::string fmt = DetectArchiveFormat(archivePath);
    if (fmt == "zip") {
        return ListZipArchive(archivePath);
    }
    if (fmt == "tar") {
        return ListTarLikeArchive(archivePath, false);
    }
    if (fmt == "tar.gz") {
        return ListTarLikeArchive(archivePath, true);
    }
    if (fmt == "gz") {
        return ListGzArchive(archivePath);
    }
    return MakeListError(fmt, ErrorCode::kUnsupportedFormat, "Unsupported or unrecognized archive format.");
}

ArchiveOpResult ExtractAll(
    const std::string& archivePath,
    const std::string& destDir,
    const std::string& password) {
    if (archivePath.empty() || destDir.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Archive path and destination directory are required.");
    }
    std::error_code ec;
    if (!fs::exists(PathFromUtf8(archivePath), ec)) {
        return MakeOpError(ErrorCode::kIoError, "Archive file does not exist.");
    }

    const std::string fmt = DetectArchiveFormat(archivePath);
    if (fmt == "zip") {
        return ExtractZipAll(archivePath, destDir, password);
    }
    if (fmt == "tar") {
        return ExtractTarLikeAll(archivePath, destDir, false);
    }
    if (fmt == "tar.gz") {
        return ExtractTarLikeAll(archivePath, destDir, true);
    }
    if (fmt == "gz") {
        return ExtractGzAllOrSelected(archivePath, destDir, true);
    }
    return MakeOpError(ErrorCode::kUnsupportedFormat, "Unsupported or unrecognized archive format.");
}

ArchiveOpResult ExtractEntry(
    const std::string& archivePath,
    int32_t entryIndex,
    const std::string& destFilePath,
    const std::string& password) {
    if (archivePath.empty() || destFilePath.empty() || entryIndex < 0) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Invalid arguments for ExtractEntry.");
    }
    std::error_code ec;
    if (!fs::exists(PathFromUtf8(archivePath), ec)) {
        return MakeOpError(ErrorCode::kIoError, "Archive file does not exist.");
    }

    const std::string fmt = DetectArchiveFormat(archivePath);
    if (fmt == "zip") {
        return ExtractZipEntry(archivePath, entryIndex, destFilePath, password);
    }
    if (fmt == "tar") {
        return ExtractTarLikeEntry(archivePath, entryIndex, destFilePath, false);
    }
    if (fmt == "tar.gz") {
        return ExtractTarLikeEntry(archivePath, entryIndex, destFilePath, true);
    }
    if (fmt == "gz") {
        if (entryIndex != 0) {
            return MakeOpError(ErrorCode::kInvalidArgs, "GZ archive only has entry index 0.");
        }
        GzipMeta meta;
        std::string errCode;
        std::string errMsg;
        if (!ReadGzipMetadata(archivePath, meta, errCode, errMsg)) {
            return MakeOpError(errCode, errMsg);
        }
        return ExtractGzToFile(archivePath, PathFromUtf8(destFilePath));
    }
    return MakeOpError(ErrorCode::kUnsupportedFormat, "Unsupported or unrecognized archive format.");
}

ArchiveOpResult ExtractEntries(
    const std::string& archivePath,
    const std::vector<int32_t>& entryIndices,
    const std::string& destDir,
    bool preservePaths,
    const std::string& password) {
    if (archivePath.empty() || destDir.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Archive path and destination directory are required.");
    }
    std::error_code ec;
    if (!fs::exists(PathFromUtf8(archivePath), ec)) {
        return MakeOpError(ErrorCode::kIoError, "Archive file does not exist.");
    }

    const std::string fmt = DetectArchiveFormat(archivePath);
    if (fmt == "zip") {
        return ExtractZipEntries(archivePath, entryIndices, destDir, preservePaths, password);
    }
    if (fmt == "tar") {
        return ExtractTarLikeEntries(archivePath, entryIndices, destDir, preservePaths, false);
    }
    if (fmt == "tar.gz") {
        return ExtractTarLikeEntries(archivePath, entryIndices, destDir, preservePaths, true);
    }
    if (fmt == "gz") {
        if (entryIndices.empty()) {
            ArchiveOpResult emptyRes;
            emptyRes.ok = true;
            return emptyRes;
        }
        for (int32_t idx : entryIndices) {
            if (idx != 0) {
                return MakeOpError(ErrorCode::kInvalidArgs, "GZ archive only has entry index 0.");
            }
        }
        return ExtractGzAllOrSelected(archivePath, destDir, preservePaths);
    }
    return MakeOpError(ErrorCode::kUnsupportedFormat, "Unsupported or unrecognized archive format.");
}

ArchiveOpResult CompressPaths(
    const std::vector<std::string>& sourcePaths,
    const std::string& outputArchivePath,
    const std::string& format,
    int32_t level,
    const std::string& password) {
    if (sourcePaths.empty() || outputArchivePath.empty() || format.empty()) {
        return MakeOpError(ErrorCode::kInvalidArgs, "Source paths, output path, and format are required.");
    }

    std::string fmtLower = ToLowerAscii(format);
    if (fmtLower == "zip") {
        return CompressZip(sourcePaths, outputArchivePath, level, password);
    }
    if (fmtLower == "tar") {
        return CompressTarLike(sourcePaths, outputArchivePath, false, level);
    }
    if (fmtLower == "tar.gz" || fmtLower == "tgz") {
        return CompressTarLike(sourcePaths, outputArchivePath, true, level);
    }
    if (fmtLower == "gz") {
        return CompressGzSingle(sourcePaths, outputArchivePath, level);
    }
    return MakeOpError(ErrorCode::kUnsupportedFormat, "Unsupported output archive format: " + format);
}

} // namespace hazip
