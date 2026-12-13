// SPDX-License-Identifier: GPL-2.0-or-later
#ifndef ANDROVIA_RENEWAL_H
#define ANDROVIA_RENEWAL_H
#include <stdint.h>
#include <stddef.h>

uint64_t androvia_profile_expiry(const uint8_t *data, size_t length);
int32_t androvia_renew(const char *path, const char *peer, const uint8_t *record, size_t length,
                       const char *email, const char *password,
                       int32_t (*notify)(uintptr_t, int32_t, int32_t), uintptr_t context);
#endif
