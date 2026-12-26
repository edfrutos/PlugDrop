#ifndef CBCRYPT_H
#define CBCRYPT_H
#include <stdint.h>

/// Una ronda del bcrypt de `bcrypt_pbkdf`: dos resúmenes SHA-512 (64 bytes) dan 32 bytes.
void cbcrypt_hash(const uint8_t *sha2pass, const uint8_t *sha2salt, uint8_t *out);

#endif
