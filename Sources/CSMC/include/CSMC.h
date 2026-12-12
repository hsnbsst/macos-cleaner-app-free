#ifndef YERAC_CSMC_H
#define YERAC_CSMC_H
#include <stdint.h>
typedef struct { uint32_t type; uint32_t size; uint8_t bytes[32]; } YACSMCValue;
uint32_t yac_smc_open(void);
void yac_smc_close(uint32_t connection);
int32_t yac_smc_read(uint32_t connection, const char *key, YACSMCValue *value);
int32_t yac_smc_key(uint32_t connection, uint32_t index, char key[5]);
/* Root-only writes. The XPC API never exposes raw keys or arbitrary values. */
int32_t yac_smc_write(uint32_t connection, const char *key, const YACSMCValue *value);
uint32_t yac_power_will_sleep(void);
uint32_t yac_power_can_sleep(void);
uint32_t yac_power_did_wake(void);
#endif
