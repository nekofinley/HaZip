#ifndef HAZIP_ZIP_CRYPTO_H
#define HAZIP_ZIP_CRYPTO_H

#include <cstddef>
#include <cstdint>
#include <string>

namespace hazip {

class ZipCrypto {
public:
    ZipCrypto();

    static uint32_t Crc32Byte(uint32_t crc, uint8_t byteVal);

    void InitKeys(const std::string& password);
    uint8_t DecryptByte() const;
    void UpdateKeys(uint8_t plainByte);
    uint8_t EncryptByte(uint8_t plainByte);
    uint8_t DecryptAndAdvance(uint8_t cipherByte);

    void DecryptBuffer(uint8_t* data, size_t length);
    void EncryptBuffer(uint8_t* data, size_t length);

    bool VerifyHeader(
        const uint8_t encryptedHeader[12],
        uint32_t crc32Value,
        uint16_t dosModTime,
        uint16_t generalPurposeFlag);

    void GenerateHeader(uint8_t outEncryptedHeader[12], uint32_t crc32Value);

private:
    uint32_t keys_[3];
};

} // namespace hazip

#endif // HAZIP_ZIP_CRYPTO_H
