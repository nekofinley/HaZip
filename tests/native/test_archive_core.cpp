#include "archive_core.h"
#include "zip_crypto.h"

#include <zlib.h>

#include <cstdio>
#include <cstring>
#include <filesystem>
#include <iostream>
#include <sstream>
#include <string>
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

namespace {

#ifdef _WIN32
std::wstring Utf8ToWideTest(const std::string& utf8Str) {
    if (utf8Str.empty()) {
        return L"";
    }
    int len = MultiByteToWideChar(CP_UTF8, 0, utf8Str.data(), static_cast<int>(utf8Str.size()), nullptr, 0);
    std::wstring wide(static_cast<size_t>(len), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, utf8Str.data(), static_cast<int>(utf8Str.size()), wide.data(), len);
    return wide;
}

std::string WideToUtf8Test(const std::wstring& wideStr) {
    if (wideStr.empty()) {
        return "";
    }
    int len = WideCharToMultiByte(
        CP_UTF8, 0, wideStr.data(), static_cast<int>(wideStr.size()), nullptr, 0, nullptr, nullptr);
    std::string out(static_cast<size_t>(len), '\0');
    WideCharToMultiByte(
        CP_UTF8, 0, wideStr.data(), static_cast<int>(wideStr.size()), out.data(), len, nullptr, nullptr);
    return out;
}
#endif

fs::path TestPath(const std::string& utf8Path) {
#ifdef _WIN32
    return fs::path(Utf8ToWideTest(utf8Path));
#else
    return fs::path(utf8Path);
#endif
}

std::string TestPathToUtf8(const fs::path& fsPath) {
#ifdef _WIN32
    return WideToUtf8Test(fsPath.wstring());
#else
    return fsPath.string();
#endif
}

FILE* OpenTestFile(const fs::path& path, const char* mode) {
#ifdef _WIN32
    return _wfopen(path.c_str(), Utf8ToWideTest(mode).c_str());
#else
    return std::fopen(path.c_str(), mode);
#endif
}

void WriteBinaryFile(const fs::path& path, const std::vector<uint8_t>& data) {
    if (!path.parent_path().empty()) {
        fs::create_directories(path.parent_path());
    }
    FILE* fp = OpenTestFile(path, "wb");
    if (fp == nullptr) {
        std::cerr << "Failed creating test file: " << TestPathToUtf8(path) << "\n";
        std::exit(1);
    }
    if (!data.empty()) {
        std::fwrite(data.data(), 1, data.size(), fp);
    }
    std::fclose(fp);
}

void WriteTextFile(const fs::path& path, const std::string& text) {
    std::vector<uint8_t> bytes(text.begin(), text.end());
    WriteBinaryFile(path, bytes);
}

std::vector<uint8_t> ReadBinaryFile(const fs::path& path) {
    FILE* fp = OpenTestFile(path, "rb");
    if (fp == nullptr) {
        std::cerr << "Failed opening test file: " << TestPathToUtf8(path) << "\n";
        std::exit(1);
    }
    std::fseek(fp, 0, SEEK_END);
    long sz = std::ftell(fp);
    std::fseek(fp, 0, SEEK_SET);
    std::vector<uint8_t> data(static_cast<size_t>(sz > 0 ? sz : 0));
    if (!data.empty()) {
        std::fread(data.data(), 1, data.size(), fp);
    }
    std::fclose(fp);
    return data;
}

std::string ReadTextFile(const fs::path& path) {
    auto bytes = ReadBinaryFile(path);
    return std::string(bytes.begin(), bytes.end());
}

std::string Base64EncodeTest(const std::string& input) {
    static constexpr char kAlphabet[] =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string out;
    size_t idx = 0;
    while (idx + 3 <= input.size()) {
        uint32_t triple = (static_cast<uint32_t>(static_cast<uint8_t>(input[idx])) << 16) |
                          (static_cast<uint32_t>(static_cast<uint8_t>(input[idx + 1])) << 8) |
                          static_cast<uint32_t>(static_cast<uint8_t>(input[idx + 2]));
        out.push_back(kAlphabet[(triple >> 18) & 0x3Fu]);
        out.push_back(kAlphabet[(triple >> 12) & 0x3Fu]);
        out.push_back(kAlphabet[(triple >> 6) & 0x3Fu]);
        out.push_back(kAlphabet[triple & 0x3Fu]);
        idx += 3;
    }
    size_t rem = input.size() - idx;
    if (rem == 1) {
        uint32_t val = static_cast<uint32_t>(static_cast<uint8_t>(input[idx])) << 16;
        out.push_back(kAlphabet[(val >> 18) & 0x3Fu]);
        out.push_back(kAlphabet[(val >> 12) & 0x3Fu]);
        out.push_back('=');
        out.push_back('=');
    } else if (rem == 2) {
        uint32_t val = (static_cast<uint32_t>(static_cast<uint8_t>(input[idx])) << 16) |
                       (static_cast<uint32_t>(static_cast<uint8_t>(input[idx + 1])) << 8);
        out.push_back(kAlphabet[(val >> 18) & 0x3Fu]);
        out.push_back(kAlphabet[(val >> 12) & 0x3Fu]);
        out.push_back(kAlphabet[(val >> 6) & 0x3Fu]);
        out.push_back('=');
    }
    return out;
}

std::string JsonEscape(const std::string& input) {
    std::ostringstream oss;
    for (unsigned char ch : input) {
        switch (ch) {
            case '"': oss << "\\\""; break;
            case '\\': oss << "\\\\"; break;
            case '\b': oss << "\\b"; break;
            case '\f': oss << "\\f"; break;
            case '\n': oss << "\\n"; break;
            case '\r': oss << "\\r"; break;
            case '\t': oss << "\\t"; break;
            default:
                if (ch < 0x20 || ch >= 0x80) {
                    char buf[8]{};
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned int>(ch));
                    oss << buf;
                } else {
                    oss << static_cast<char>(ch);
                }
                break;
        }
    }
    return oss.str();
}

void PrintOpJson(const hazip::ArchiveOpResult& res) {
    std::cout << "{"
              << "\"ok\":" << (res.ok ? "true" : "false") << ","
              << "\"processedFiles\":" << res.processedFiles << ","
              << "\"totalBytes\":" << res.totalBytes << ","
              << "\"errorCode\":\"" << JsonEscape(res.errorCode) << "\","
              << "\"errorMessage\":\"" << JsonEscape(res.errorMessage) << "\""
              << "}\n";
}

void PrintListJson(const hazip::ArchiveListResult& res) {
    std::cout << "{"
              << "\"ok\":" << (res.ok ? "true" : "false") << ","
              << "\"format\":\"" << JsonEscape(res.format) << "\","
              << "\"totalEntries\":" << res.totalEntries << ","
              << "\"totalCompressedSize\":" << res.totalCompressedSize << ","
              << "\"totalUncompressedSize\":" << res.totalUncompressedSize << ","
              << "\"isEncrypted\":" << (res.isEncrypted ? "true" : "false") << ","
              << "\"errorCode\":\"" << JsonEscape(res.errorCode) << "\","
              << "\"errorMessage\":\"" << JsonEscape(res.errorMessage) << "\","
              << "\"entries\":[";
    for (size_t idx = 0; idx < res.entries.size(); ++idx) {
        const auto& entry = res.entries[idx];
        if (idx > 0) {
            std::cout << ",";
        }
        std::cout << "{"
                  << "\"index\":" << entry.index << ","
                  << "\"rawNameBase64\":\"" << Base64EncodeTest(entry.rawName) << "\","
                  << "\"isUtf8\":" << (entry.isUtf8 ? "true" : "false") << ","
                  << "\"isDirectory\":" << (entry.isDirectory ? "true" : "false") << ","
                  << "\"compressedSize\":" << entry.compressedSize << ","
                  << "\"uncompressedSize\":" << entry.uncompressedSize << ","
                  << "\"modifiedTimeMs\":" << entry.modifiedTimeMs << ","
                  << "\"crc32\":" << entry.crc32 << ","
                  << "\"method\":\"" << JsonEscape(entry.method) << "\","
                  << "\"isEncrypted\":" << (entry.isEncrypted ? "true" : "false")
                  << "}";
    }
    std::cout << "]}\n";
}

#define ASSERT_TRUE(cond)                                                                         \
    do {                                                                                          \
        if (!(cond)) {                                                                            \
            std::cerr << "ASSERT_TRUE failed at line " << __LINE__ << ": " << #cond << "\n";      \
            std::exit(1);                                                                         \
        }                                                                                         \
    } while (false)

#define ASSERT_EQ(actual, expected)                                                               \
    do {                                                                                          \
        if (!((actual) == (expected))) {                                                          \
            std::cerr << "ASSERT_EQ failed at line " << __LINE__ << ": " << #actual               \
                      << " != " << #expected << " (" << (actual) << " vs " << (expected) << ")\n";\
            std::exit(1);                                                                         \
        }                                                                                         \
    } while (false)

#define ASSERT_BYTES_EQ(actual, expected)                                                         \
    do {                                                                                          \
        const auto& actualRef = (actual);                                                         \
        const auto& expectedRef = (expected);                                                     \
        if (actualRef != expectedRef) {                                                           \
            std::cerr << "ASSERT_BYTES_EQ failed at line " << __LINE__ << ": " << #actual         \
                      << " size=" << actualRef.size() << " vs " << #expected                      \
                      << " size=" << expectedRef.size() << "\n";                                  \
            std::exit(1);                                                                         \
        }                                                                                         \
    } while (false)

std::vector<uint8_t> MakeDeterministicBytes(size_t count) {
    std::vector<uint8_t> data(count);
    uint32_t state = 0xCAFEBABEu;
    for (size_t idx = 0; idx < count; ++idx) {
        state = state * 1664525u + 1013904223u;
        data[idx] = static_cast<uint8_t>((state >> 24) ^ (idx & 0x3Fu));
    }
    return data;
}

void TestZipCrypto() {
    std::cout << "[Test] ZipCrypto... ";
    const std::string password = "SecretPassword!123";
    const std::string plaintext = "Hello PKWARE ZipCrypto stream cipher test payload!";

    uint32_t payloadCrc = static_cast<uint32_t>(
        crc32(0L, reinterpret_cast<const Bytef*>(plaintext.data()), static_cast<uInt>(plaintext.size())));

    hazip::ZipCrypto enc;
    enc.InitKeys(password);
    uint8_t header[12]{};
    enc.GenerateHeader(header, payloadCrc);

    std::vector<uint8_t> cipher(plaintext.begin(), plaintext.end());
    enc.EncryptBuffer(cipher.data(), cipher.size());
    ASSERT_TRUE(std::memcmp(cipher.data(), plaintext.data(), plaintext.size()) != 0);

    hazip::ZipCrypto dec;
    dec.InitKeys(password);
    ASSERT_TRUE(dec.VerifyHeader(header, payloadCrc, 0, 0));
    dec.DecryptBuffer(cipher.data(), cipher.size());
    ASSERT_EQ(std::string(cipher.begin(), cipher.end()), plaintext);

    // Bit 3 data descriptor check using dosModTime.
    uint16_t dosModTime = 0x5A34u;
    hazip::ZipCrypto bit3Enc;
    bit3Enc.InitKeys(password);
    uint8_t bit3Header[12]{};
    bit3Enc.GenerateHeader(bit3Header, static_cast<uint32_t>(dosModTime) << 16);

    hazip::ZipCrypto bit3Dec;
    bit3Dec.InitKeys(password);
    ASSERT_TRUE(bit3Dec.VerifyHeader(bit3Header, 0x11223344u, dosModTime, 0x0008u));

    // Wrong password verification should fail (test multiple wrong passwords to avoid 1/256 fluke).
    int failCount = 0;
    for (int attempt = 0; attempt < 5; ++attempt) {
        hazip::ZipCrypto wrong;
        wrong.InitKeys("WrongPass_" + std::to_string(attempt));
        if (!wrong.VerifyHeader(header, payloadCrc, 0, 0)) {
            ++failCount;
        }
    }
    ASSERT_TRUE(failCount >= 4);
    std::cout << "OK\n";
}

void TestSanitizeRelativePath() {
    std::cout << "[Test] SanitizeRelativePath... ";
    std::string out;

    ASSERT_TRUE(!hazip::SanitizeRelativePath("", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath(".", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("./", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("../secret.txt", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("a/b/../../../evil.txt", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("a\\..\\..\\evil.txt", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("/etc/passwd", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("\\Windows\\System32", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("C:\\evil.txt", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("d:relative.txt", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath("sub/D:bad.txt", out));
    ASSERT_TRUE(!hazip::SanitizeRelativePath(std::string("bad\0name.txt", 12), out));

    ASSERT_TRUE(hazip::SanitizeRelativePath("dir/file.txt", out));
    ASSERT_EQ(out, "dir/file.txt");

    ASSERT_TRUE(hazip::SanitizeRelativePath("./a//./b\\c.txt", out));
    ASSERT_EQ(out, "a/b/c.txt");

    ASSERT_TRUE(hazip::SanitizeRelativePath("docs/中文文件.txt", out));
    ASSERT_EQ(out, "docs/中文文件.txt");
    std::cout << "OK\n";
}

void TestZipEndToEnd(const fs::path& workDir) {
    std::cout << "[Test] ZIP Store/Deflate & Crypto... ";
    fs::path srcDir = workDir / "zip_src";
    fs::create_directories(srcDir / "empty_dir");
    std::vector<uint8_t> bigPayload = MakeDeterministicBytes(300 * 1024 + 17);

    WriteTextFile(srcDir / "hello.txt", "Hello HaZip World!");
    WriteBinaryFile(srcDir / "empty.bin", {});
    WriteBinaryFile(srcDir / "nested" / "big.bin", bigPayload);
    WriteTextFile(srcDir / TestPath("中文目录") / TestPath("测试_文档.txt"), "UTF-8 Chinese Content 测试内容");

    std::vector<std::string> sources = {TestPathToUtf8(srcDir)};
    std::string zipDeflatePath = TestPathToUtf8(workDir / "out_deflate.zip");
    std::string zipStorePath = TestPathToUtf8(workDir / "out_store.zip");
    std::string zipEncPath = TestPathToUtf8(workDir / "out_encrypted.zip");

    auto compDeflate = hazip::CompressPaths(sources, zipDeflatePath, "zip", 6);
    ASSERT_TRUE(compDeflate.ok);
    ASSERT_EQ(compDeflate.processedFiles, 4);
    ASSERT_EQ(hazip::DetectArchiveFormat(zipDeflatePath), "zip");

    auto compStore = hazip::CompressPaths(sources, zipStorePath, "zip", 0);
    ASSERT_TRUE(compStore.ok);
    ASSERT_EQ(compStore.processedFiles, 4);

    // Rename to .bin and confirm magic detection still returns "zip".
    fs::path disguisedZip = workDir / "disguised.bin";
    fs::copy_file(TestPath(zipDeflatePath), disguisedZip, fs::copy_options::overwrite_existing);
    ASSERT_EQ(hazip::DetectArchiveFormat(TestPathToUtf8(disguisedZip)), "zip");

    auto listRes = hazip::ListArchive(zipDeflatePath);
    ASSERT_TRUE(listRes.ok);
    ASSERT_EQ(listRes.format, "zip");
    ASSERT_EQ(listRes.totalEntries, 8);
    ASSERT_TRUE(!listRes.isEncrypted);

    int bigIdx = -1;
    int chineseIdx = -1;
    for (const auto& entry : listRes.entries) {
        ASSERT_TRUE(entry.isUtf8);
        if (entry.rawName == "zip_src/nested/big.bin") {
            bigIdx = entry.index;
            ASSERT_EQ(entry.uncompressedSize, bigPayload.size());
            ASSERT_EQ(entry.method, "Deflate");
        } else if (entry.rawName == "zip_src/中文目录/测试_文档.txt") {
            chineseIdx = entry.index;
        }
    }
    ASSERT_TRUE(bigIdx >= 0);
    ASSERT_TRUE(chineseIdx >= 0);

    // ExtractAll verification
    fs::path extractAllDir = workDir / "zip_extract_all";
    auto extAll = hazip::ExtractAll(zipDeflatePath, TestPathToUtf8(extractAllDir));
    ASSERT_TRUE(extAll.ok);
    ASSERT_EQ(extAll.processedFiles, 4);
    ASSERT_TRUE(fs::is_directory(extractAllDir / "zip_src" / "empty_dir"));
    ASSERT_EQ(ReadTextFile(extractAllDir / "zip_src" / "hello.txt"), "Hello HaZip World!");
    ASSERT_TRUE(ReadBinaryFile(extractAllDir / "zip_src" / "empty.bin").empty());
    ASSERT_BYTES_EQ(ReadBinaryFile(extractAllDir / "zip_src" / "nested" / "big.bin"), bigPayload);
    ASSERT_EQ(
        ReadTextFile(extractAllDir / "zip_src" / TestPath("中文目录") / TestPath("测试_文档.txt")),
        "UTF-8 Chinese Content 测试内容");

    // ExtractEntry single entry
    fs::path singleOut = workDir / "single_big.bin";
    auto extOne = hazip::ExtractEntry(zipStorePath, bigIdx, TestPathToUtf8(singleOut));
    ASSERT_TRUE(extOne.ok);
    ASSERT_EQ(extOne.processedFiles, 1);
    ASSERT_BYTES_EQ(ReadBinaryFile(singleOut), bigPayload);

    // ExtractEntries flat & preserved
    fs::path flatDir = workDir / "zip_flat";
    auto extFlat = hazip::ExtractEntries(zipDeflatePath, {bigIdx, chineseIdx}, TestPathToUtf8(flatDir), false);
    ASSERT_TRUE(extFlat.ok);
    ASSERT_EQ(extFlat.processedFiles, 2);
    ASSERT_BYTES_EQ(ReadBinaryFile(flatDir / "big.bin"), bigPayload);
    ASSERT_EQ(ReadTextFile(flatDir / TestPath("测试_文档.txt")), "UTF-8 Chinese Content 测试内容");

    // Encrypted ZIP tests
    const std::string password = "HaZip#Password2026";
    auto compEnc = hazip::CompressPaths(sources, zipEncPath, "zip", 6, password);
    ASSERT_TRUE(compEnc.ok);

    auto encList = hazip::ListArchive(zipEncPath);
    ASSERT_TRUE(encList.ok);
    ASSERT_TRUE(encList.isEncrypted);

    fs::path encOut = workDir / "zip_enc_out";
    auto noPwdRes = hazip::ExtractAll(zipEncPath, TestPathToUtf8(encOut), "");
    ASSERT_TRUE(!noPwdRes.ok);
    ASSERT_EQ(noPwdRes.errorCode, hazip::ErrorCode::kPasswordRequired);

    auto badPwdRes = hazip::ExtractAll(zipEncPath, TestPathToUtf8(encOut), "WrongPassword999");
    ASSERT_TRUE(!badPwdRes.ok);
    ASSERT_EQ(badPwdRes.errorCode, hazip::ErrorCode::kWrongPassword);
    ASSERT_TRUE(!fs::exists(encOut / "zip_src" / "nested" / "big.bin"));

    auto okPwdRes = hazip::ExtractAll(zipEncPath, TestPathToUtf8(encOut), password);
    ASSERT_TRUE(okPwdRes.ok);
    ASSERT_EQ(okPwdRes.processedFiles, 4);
    ASSERT_BYTES_EQ(ReadBinaryFile(encOut / "zip_src" / "nested" / "big.bin"), bigPayload);
    ASSERT_EQ(
        ReadTextFile(encOut / "zip_src" / TestPath("中文目录") / TestPath("测试_文档.txt")),
        "UTF-8 Chinese Content 测试内容");

    std::cout << "OK\n";
}

void TestTarTarGzAndGz(const fs::path& workDir) {
    std::cout << "[Test] TAR / TAR.GZ / GZ... ";
    fs::path srcDir = workDir / "tar_src";
    std::string longSubdir =
        "very_long_directory_name_segment_exceeding_one_hundred_bytes_for_gnu_longname_verification_"
        "extra_padding_0123456789";
    fs::path longFile = srcDir / longSubdir / "deep_long_file_name_test_0123456789abcdef.txt";
    WriteTextFile(longFile, "Long path content in TAR!");
    WriteTextFile(srcDir / TestPath("中文文件_tar.txt"), "TAR Chinese UTF-8 content");
    std::vector<uint8_t> binData = MakeDeterministicBytes(140 * 1024 + 33);
    WriteBinaryFile(srcDir / "payload.bin", binData);

    std::string tarPath = TestPathToUtf8(workDir / "archive.tar");
    std::string tgzPath = TestPathToUtf8(workDir / "archive.tar.gz");
    std::string disguisedTgz = TestPathToUtf8(workDir / "archive_tgz.bin");

    auto compTar = hazip::CompressPaths({TestPathToUtf8(srcDir)}, tarPath, "tar", 0);
    ASSERT_TRUE(compTar.ok);
    ASSERT_EQ(compTar.processedFiles, 3);
    ASSERT_EQ(hazip::DetectArchiveFormat(tarPath), "tar");

    auto compTgz = hazip::CompressPaths({TestPathToUtf8(srcDir)}, tgzPath, "tar.gz", 6);
    ASSERT_TRUE(compTgz.ok);
    ASSERT_EQ(compTgz.processedFiles, 3);
    fs::copy_file(TestPath(tgzPath), TestPath(disguisedTgz), fs::copy_options::overwrite_existing);
    ASSERT_EQ(hazip::DetectArchiveFormat(disguisedTgz), "tar.gz");

    auto listTgz = hazip::ListArchive(tgzPath);
    ASSERT_TRUE(listTgz.ok);
    ASSERT_EQ(listTgz.format, "tar.gz");

    int payloadIdx = -1;
    int longIdx = -1;
    for (const auto& entry : listTgz.entries) {
        if (entry.rawName == "tar_src/payload.bin") {
            payloadIdx = entry.index;
        } else if (entry.rawName.find(longSubdir) != std::string::npos && !entry.isDirectory) {
            longIdx = entry.index;
        }
    }
    ASSERT_TRUE(payloadIdx >= 0);
    ASSERT_TRUE(longIdx >= 0);

    fs::path tgzOut = workDir / "tgz_extract";
    auto extTgz = hazip::ExtractAll(tgzPath, TestPathToUtf8(tgzOut));
    ASSERT_TRUE(extTgz.ok);
    ASSERT_EQ(extTgz.processedFiles, 3);
    ASSERT_BYTES_EQ(ReadBinaryFile(tgzOut / "tar_src" / "payload.bin"), binData);
    ASSERT_EQ(ReadTextFile(tgzOut / "tar_src" / longSubdir / "deep_long_file_name_test_0123456789abcdef.txt"),
              "Long path content in TAR!");

    fs::path tarFlat = workDir / "tar_flat";
    auto extTarSel = hazip::ExtractEntries(tarPath, {payloadIdx, longIdx}, TestPathToUtf8(tarFlat), false);
    ASSERT_TRUE(extTarSel.ok);
    ASSERT_EQ(extTarSel.processedFiles, 2);
    ASSERT_BYTES_EQ(ReadBinaryFile(tarFlat / "payload.bin"), binData);
    ASSERT_EQ(ReadTextFile(tarFlat / "deep_long_file_name_test_0123456789abcdef.txt"),
              "Long path content in TAR!");

    // Single-file GZ tests
    std::string gzSrc = TestPathToUtf8(srcDir / "payload.bin");
    std::string gzPath = TestPathToUtf8(workDir / "payload.bin.gz");
    std::string disguisedGz = TestPathToUtf8(workDir / "payload_gz.bin");

    auto badGzMulti = hazip::CompressPaths(
        {gzSrc, TestPathToUtf8(srcDir / TestPath("中文文件_tar.txt"))}, gzPath, "gz", 6);
    ASSERT_TRUE(!badGzMulti.ok);
    ASSERT_EQ(badGzMulti.errorCode, hazip::ErrorCode::kInvalidArgs);

    auto compGz = hazip::CompressPaths({gzSrc}, gzPath, "gz", 6);
    ASSERT_TRUE(compGz.ok);
    fs::copy_file(TestPath(gzPath), TestPath(disguisedGz), fs::copy_options::overwrite_existing);
    ASSERT_EQ(hazip::DetectArchiveFormat(disguisedGz), "gz");

    auto listGz = hazip::ListArchive(gzPath);
    ASSERT_TRUE(listGz.ok);
    ASSERT_EQ(listGz.format, "gz");
    ASSERT_EQ(listGz.totalEntries, 1);
    ASSERT_EQ(listGz.entries[0].rawName, "payload.bin");
    ASSERT_EQ(listGz.entries[0].uncompressedSize, binData.size());

    fs::path gzOutDir = workDir / "gz_extract";
    auto extGz = hazip::ExtractAll(gzPath, TestPathToUtf8(gzOutDir));
    ASSERT_TRUE(extGz.ok);
    ASSERT_EQ(extGz.processedFiles, 1);
    ASSERT_BYTES_EQ(ReadBinaryFile(gzOutDir / "payload.bin"), binData);

    std::cout << "OK\n";
}

void TestErrorCases(const fs::path& workDir) {
    std::cout << "[Test] Error Handling... ";

    auto missingRes = hazip::ListArchive(TestPathToUtf8(workDir / "does_not_exist.zip"));
    ASSERT_TRUE(!missingRes.ok);
    ASSERT_EQ(missingRes.errorCode, hazip::ErrorCode::kIoError);

    fs::path badFile = workDir / "random.dat";
    WriteTextFile(badFile, "not an archive at all");
    auto unsupRes = hazip::ListArchive(TestPathToUtf8(badFile));
    ASSERT_TRUE(!unsupRes.ok);
    ASSERT_EQ(unsupRes.errorCode, hazip::ErrorCode::kUnsupportedFormat);

    fs::path corruptZip = workDir / "corrupt.zip";
    WriteBinaryFile(corruptZip, {'P', 'K', 0x03, 0x04, 0x14, 0x00, 0x00, 0x00});
    auto corruptZipRes = hazip::ListArchive(TestPathToUtf8(corruptZip));
    ASSERT_TRUE(!corruptZipRes.ok);
    ASSERT_EQ(corruptZipRes.errorCode, hazip::ErrorCode::kCorruptArchive);

    fs::path corruptGz = workDir / "corrupt.gz";
    WriteBinaryFile(corruptGz, {0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03, 0xFF, 0xFF});
    auto corruptGzRes = hazip::ListArchive(TestPathToUtf8(corruptGz));
    ASSERT_TRUE(!corruptGzRes.ok);
    ASSERT_EQ(corruptGzRes.errorCode, hazip::ErrorCode::kCorruptArchive);

    std::string validZip = TestPathToUtf8(workDir / "out_deflate.zip");
    auto badIdx = hazip::ExtractEntry(validZip, 999, TestPathToUtf8(workDir / "oob.bin"));
    ASSERT_TRUE(!badIdx.ok);
    ASSERT_EQ(badIdx.errorCode, hazip::ErrorCode::kInvalidArgs);

    std::cout << "OK\n";
}

std::vector<int32_t> ParseCommaIndices(const std::string& csv) {
    std::vector<int32_t> indices;
    if (csv.empty()) {
        return indices;
    }
    std::stringstream ss(csv);
    std::string token;
    while (std::getline(ss, token, ',')) {
        if (!token.empty()) {
            indices.push_back(std::stoi(token));
        }
    }
    return indices;
}

int RunSelfTests() {
    fs::path workDir = fs::temp_directory_path() / "hazip_native_unit_tests";
    std::error_code ec;
    fs::remove_all(workDir, ec);
    fs::create_directories(workDir);

    TestZipCrypto();
    TestSanitizeRelativePath();
    TestZipEndToEnd(workDir);
    TestTarTarGzAndGz(workDir);
    TestErrorCases(workDir);

    fs::remove_all(workDir, ec);
    std::cout << "All C++ native unit tests PASSED!\n";
    return 0;
}

} // namespace

int main(int argc, char** argv) {
    if (argc <= 1) {
        return RunSelfTests();
    }

    std::string cmd = argv[1];
    if (cmd == "--detect" && argc >= 3) {
        std::cout << hazip::DetectArchiveFormat(argv[2]) << "\n";
        return 0;
    }
    if (cmd == "--list" && argc >= 3) {
        PrintListJson(hazip::ListArchive(argv[2]));
        return 0;
    }
    if (cmd == "--extract-all" && argc >= 4) {
        std::string pwd = (argc >= 5) ? argv[4] : "";
        PrintOpJson(hazip::ExtractAll(argv[2], argv[3], pwd));
        return 0;
    }
    if (cmd == "--extract-entry" && argc >= 5) {
        int32_t idx = std::stoi(argv[3]);
        std::string pwd = (argc >= 6) ? argv[5] : "";
        PrintOpJson(hazip::ExtractEntry(argv[2], idx, argv[4], pwd));
        return 0;
    }
    if (cmd == "--extract-entries" && argc >= 6) {
        auto indices = ParseCommaIndices(argv[3]);
        bool preserve = (std::string(argv[5]) == "1" || std::string(argv[5]) == "true");
        std::string pwd = (argc >= 7) ? argv[6] : "";
        PrintOpJson(hazip::ExtractEntries(argv[2], indices, argv[4], preserve, pwd));
        return 0;
    }
    if (cmd == "--compress" && argc >= 7) {
        std::string fmt = argv[2];
        int32_t level = std::stoi(argv[3]);
        std::string outPath = argv[4];
        std::string pwd = argv[5];
        std::vector<std::string> sources;
        for (int argIdx = 6; argIdx < argc; ++argIdx) {
            sources.emplace_back(argv[argIdx]);
        }
        PrintOpJson(hazip::CompressPaths(sources, outPath, fmt, level, pwd));
        return 0;
    }

    std::cerr << "Invalid CLI arguments.\n";
    return 2;
}
