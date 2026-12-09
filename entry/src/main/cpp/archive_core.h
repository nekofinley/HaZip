#ifndef HAZIP_ARCHIVE_CORE_H
#define HAZIP_ARCHIVE_CORE_H

#include <cstdint>
#include <string>
#include <vector>

namespace hazip {

namespace ErrorCode {
inline constexpr const char* kNone = "";
inline constexpr const char* kPasswordRequired = "PASSWORD_REQUIRED";
inline constexpr const char* kWrongPassword = "WRONG_PASSWORD";
inline constexpr const char* kUnsupportedFormat = "UNSUPPORTED_FORMAT";
inline constexpr const char* kIoError = "IO_ERROR";
inline constexpr const char* kCorruptArchive = "CORRUPT_ARCHIVE";
inline constexpr const char* kPathTraversal = "PATH_TRAVERSAL";
inline constexpr const char* kInvalidArgs = "INVALID_ARGS";
} // namespace ErrorCode

struct ArchiveEntryInfo {
    int32_t index = 0;
    std::string rawName;
    bool isUtf8 = true;
    bool isDirectory = false;
    uint64_t compressedSize = 0;
    uint64_t uncompressedSize = 0;
    int64_t modifiedTimeMs = 0;
    uint32_t crc32 = 0;
    std::string method;
    bool isEncrypted = false;
};

struct ArchiveListResult {
    bool ok = false;
    std::string format = "unknown";
    int32_t totalEntries = 0;
    uint64_t totalCompressedSize = 0;
    uint64_t totalUncompressedSize = 0;
    bool isEncrypted = false;
    std::string errorCode;
    std::string errorMessage;
    std::vector<ArchiveEntryInfo> entries;
};

struct ArchiveOpResult {
    bool ok = false;
    int32_t processedFiles = 0;
    uint64_t totalBytes = 0;
    std::string errorCode;
    std::string errorMessage;
};

std::string DetectArchiveFormat(const std::string& path);

bool SanitizeRelativePath(const std::string& raw, std::string& outSafe);

ArchiveListResult ListArchive(const std::string& archivePath);

ArchiveOpResult ExtractAll(
    const std::string& archivePath,
    const std::string& destDir,
    const std::string& password = "");

ArchiveOpResult ExtractEntry(
    const std::string& archivePath,
    int32_t entryIndex,
    const std::string& destFilePath,
    const std::string& password = "");

ArchiveOpResult ExtractEntries(
    const std::string& archivePath,
    const std::vector<int32_t>& entryIndices,
    const std::string& destDir,
    bool preservePaths,
    const std::string& password = "");

ArchiveOpResult CompressPaths(
    const std::vector<std::string>& sourcePaths,
    const std::string& outputArchivePath,
    const std::string& format,
    int32_t level,
    const std::string& password = "");

} // namespace hazip

#endif // HAZIP_ARCHIVE_CORE_H
