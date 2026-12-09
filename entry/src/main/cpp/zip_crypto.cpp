#include "zip_crypto.h"

#include <array>
#include <atomic>
#include <chrono>
#include <cstring>
#include <random>

namespace hazip {

namespace {

constexpr uint32_t kInitialKey0 = 0x12345678u;
constexpr uint32_t kInitialKey1 = 0x23456789u;
constexpr uint32_t kInitialKey2 = 0x34567890u;
constexpr uint32_t kCrc32Poly = 0xEDB88320u;

const std::array<uint32_t, 256>& GetCrc32Table() {
    static const std::array<uint32_t, 256> kTable = []() {
        std::array<uint32_t, 256> table{};
        for (uint32_t entryIdx = 0; entryIdx < 256; ++entryIdx) {
            uint32_t crc = entryIdx;
            for (uint32_t bitIdx = 0; bitIdx < 8; ++bitIdx) {
                if ((crc & 1u) != 0u) {
                    crc = (crc >> 1) ^ kCrc32Poly;
                } else {
                    crc >>= 1;
                }
            }
            table[entryIdx] = crc;
        }
        return table;
    }();
    return kTable;
}

std::atomic<uint64_t> gHeaderNonce{0};

} // namespace

ZipCrypto::ZipCrypto() : keys_{kInitialKey0, kInitialKey1, kInitialKey2} {}

uint32_t ZipCrypto::Crc32Byte(uint32_t crc, uint8_t byteVal) {
    const auto& table = GetCrc32Table();
    return (crc >> 8) ^ table[(crc ^ static_cast<uint32_t>(byteVal)) & 0xFFu];
}

void ZipCrypto::InitKeys(const std::string& password) {
    keys_[0] = kInitialKey0;
    keys_[1] = kInitialKey1;
    keys_[2] = kInitialKey2;
    for (unsigned char ch : password) {
        UpdateKeys(static_cast<uint8_t>(ch));
    }
}

uint8_t ZipCrypto::DecryptByte() const {
    uint16_t temp = static_cast<uint16_t>((keys_[2] & 0xFFFFu) | 2u);
    uint32_t product = static_cast<uint32_t>(temp) * static_cast<uint32_t>(temp ^ 1u);
    return static_cast<uint8_t>((product >> 8) & 0xFFu);
}

void ZipCrypto::UpdateKeys(uint8_t plainByte) {
    keys_[0] = Crc32Byte(keys_[0], plainByte);
    keys_[1] = (keys_[1] + (keys_[0] & 0xFFu)) * 134775813u + 1u;
    keys_[2] = Crc32Byte(keys_[2], static_cast<uint8_t>((keys_[1] >> 24) & 0xFFu));
}

uint8_t ZipCrypto::EncryptByte(uint8_t plainByte) {
    uint8_t keystream = DecryptByte();
    UpdateKeys(plainByte);
    return static_cast<uint8_t>(plainByte ^ keystream);
}

uint8_t ZipCrypto::DecryptAndAdvance(uint8_t cipherByte) {
    uint8_t plainByte = static_cast<uint8_t>(cipherByte ^ DecryptByte());
    UpdateKeys(plainByte);
    return plainByte;
}

void ZipCrypto::DecryptBuffer(uint8_t* data, size_t length) {
    if (data == nullptr || length == 0) {
        return;
    }
    for (size_t offset = 0; offset < length; ++offset) {
        data[offset] = DecryptAndAdvance(data[offset]);
    }
}

void ZipCrypto::EncryptBuffer(uint8_t* data, size_t length) {
    if (data == nullptr || length == 0) {
        return;
    }
    for (size_t offset = 0; offset < length; ++offset) {
        data[offset] = EncryptByte(data[offset]);
    }
}

bool ZipCrypto::VerifyHeader(
    const uint8_t encryptedHeader[12],
    uint32_t crc32Value,
    uint16_t dosModTime,
    uint16_t generalPurposeFlag) {
    uint8_t decrypted[12]{};
    std::memcpy(decrypted, encryptedHeader, 12);
    DecryptBuffer(decrypted, 12);

    uint8_t expectedCheck = 0;
    if ((generalPurposeFlag & 0x0008u) != 0u) {
        expectedCheck = static_cast<uint8_t>((dosModTime >> 8) & 0xFFu);
    } else {
        expectedCheck = static_cast<uint8_t>((crc32Value >> 24) & 0xFFu);
    }
    return decrypted[11] == expectedCheck;
}

void ZipCrypto::GenerateHeader(uint8_t outEncryptedHeader[12], uint32_t crc32Value) {
    std::random_device rd;
    uint64_t timeSeed = static_cast<uint64_t>(
        std::chrono::high_resolution_clock::now().time_since_epoch().count());
    uint64_t nonce = gHeaderNonce.fetch_add(1u, std::memory_order_relaxed);
    std::seed_seq seedSeq{
        rd(),
        rd(),
        static_cast<uint32_t>(timeSeed & 0xFFFFFFFFu),
        static_cast<uint32_t>((timeSeed >> 32) & 0xFFFFFFFFu),
        static_cast<uint32_t>(nonce & 0xFFFFFFFFu),
        static_cast<uint32_t>((nonce >> 32) & 0xFFFFFFFFu)
    };
    std::mt19937 rng(seedSeq);
    std::uniform_int_distribution<uint32_t> dist(0u, 255u);

    for (size_t byteIdx = 0; byteIdx < 11; ++byteIdx) {
        outEncryptedHeader[byteIdx] = static_cast<uint8_t>(dist(rng));
    }
    outEncryptedHeader[11] = static_cast<uint8_t>((crc32Value >> 24) & 0xFFu);
    EncryptBuffer(outEncryptedHeader, 12);
}

} // namespace hazip
