/* AppleSMC wire layout informed by Stats (MIT, Serhiy Mytrovtsiy).
   See Resources/SMC-reference-LICENSE.txt. No external process or kernel extension. */
#include "CSMC.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/IOMessage.h>
#include <unistd.h>
#include <stddef.h>
#include <string.h>
typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } Version;
typedef struct { uint16_t version, length; uint32_t cpu, gpu, memory; } Limits;
typedef struct { uint32_t size, type; uint8_t attributes; } KeyInfo;
typedef struct {
    uint32_t key; Version version; Limits limits; KeyInfo info;
    uint8_t result, status, command; uint32_t index; uint8_t bytes[32];
} Packet;
_Static_assert(sizeof(Packet) == 80 && offsetof(Packet, bytes) == 48, "AppleSMC ABI mismatch");
static uint32_t fourcc(const char *key) {
    return ((uint32_t)(uint8_t)key[0]<<24)|((uint32_t)(uint8_t)key[1]<<16)|((uint32_t)(uint8_t)key[2]<<8)|(uint8_t)key[3];
}
static int valid(const char *key) { return key && strlen(key)==4; }
static int32_t call(uint32_t c, Packet *in, Packet *out) {
    size_t size=sizeof(*out); memset(out,0,size);
    kern_return_t result=IOConnectCallStructMethod(c,2,in,sizeof(*in),out,&size);
    if(result!=KERN_SUCCESS) return result;
    if(size!=sizeof(*out)) return kIOReturnBadArgument;
    if(out->result!=0) return (int32_t)(0x01000000u | out->result);
    return KERN_SUCCESS;
}
uint32_t yac_smc_open(void) {
    io_service_t service=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSMC"));
    if(!service) return 0;
    io_connect_t c=0; kern_return_t result=IOServiceOpen(service,mach_task_self(),0,&c);
    IOObjectRelease(service); return result==KERN_SUCCESS ? c : 0;
}
void yac_smc_close(uint32_t c) { if(c) IOServiceClose(c); }
int32_t yac_smc_read(uint32_t c,const char *key,YACSMCValue *value) {
    if(!c || !valid(key) || !value) return kIOReturnBadArgument;
    Packet in={0},out={0}; in.key=fourcc(key);in.command=9;
    int32_t r=call(c,&in,&out);if(r) return r;
    if(out.info.size==0 || out.info.size>32) return kIOReturnBadArgument;
    value->size=out.info.size;value->type=out.info.type;
    in.info.size=out.info.size;in.command=5;
    r=call(c,&in,&out);if(r) return r;
    memcpy(value->bytes,out.bytes,value->size);return 0;
}
int32_t yac_smc_key(uint32_t c,uint32_t index,char key[5]) {
    if(!c || !key) return kIOReturnBadArgument;
    Packet in={0},out={0};in.command=8;in.index=index;
    int32_t r=call(c,&in,&out);if(r) return r;
    for(int i=0;i<4;i++) key[i]=(char)(out.key>>(24-8*i));key[4]=0;return 0;
}
int32_t yac_smc_write(uint32_t c,const char *key,const YACSMCValue *v) {
    if(geteuid()!=0) return kIOReturnNotPrivileged;
    if(!c || !valid(key) || !v || v->size==0 || v->size>32) return kIOReturnBadArgument;
    /* Firmware test/unlock keys, minimum RPM, arbitrary thermal controls are never allowed. */
    int mode=key[0]=='F' && key[1]>='0' && key[1]<='5' && !strcmp(key+2,"Md");
    int target=key[0]=='F' && key[1]>='0' && key[1]<='5' && !strcmp(key+2,"Tg");
    if(!mode && !target && strcmp(key,"FS! ")) return kIOReturnNotPermitted;
    Packet in={0},out={0};in.key=fourcc(key);in.command=6;in.info.size=v->size;
    memcpy(in.bytes,v->bytes,v->size);return call(c,&in,&out);
}

uint32_t yac_power_will_sleep(void){return kIOMessageSystemWillSleep;}
uint32_t yac_power_can_sleep(void){return kIOMessageCanSystemSleep;}
uint32_t yac_power_did_wake(void){return kIOMessageSystemHasPoweredOn;}
