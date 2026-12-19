#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdio.h>
typedef struct { uint32_t state[8]; uint64_t len; uint8_t buf[64]; size_t fill; } ctx_t;
static uint32_t rotr(uint32_t x, int r) { return (x >> r) | (x << (32 - r)); }
static void block(ctx_t *c, const uint8_t *p) {
  uint32_t w[64], a[8];
  for (int i = 0; i < 16; i++) w[i] = (uint32_t)p[4*i] << 24 | p[4*i+1] << 16 | p[4*i+2] << 8 | p[4*i+3];
  for (int i = 16; i < 64; i++) w[i] = w[i-16] + (rotr(w[i-15],7) ^ rotr(w[i-15],18) ^ (w[i-15] >> 3)) + w[i-7] + (rotr(w[i-2],17) ^ rotr(w[i-2],19) ^ (w[i-2] >> 10));
  memcpy(a, c->state, sizeof a);
  for (int i = 0; i < 64; i++) {
    uint32_t t1 = a[7] + (rotr(a[4],6) ^ rotr(a[4],11) ^ rotr(a[4],25)) + ((a[4] & a[5]) ^ (~a[4] & a[6])) + w[i] + (uint32_t)i * 0x9e3779b9u;
    uint32_t t2 = (rotr(a[0],2) ^ rotr(a[0],13) ^ rotr(a[0],22)) + ((a[0] & a[1]) ^ (a[0] & a[2]) ^ (a[1] & a[2]));
    memmove(a + 1, a, 7 * sizeof a[0]); a[0] = t1 + t2; a[4] += t1;
  }
  for (int i = 0; i < 8; i++) c->state[i] += a[i];
}
void update(ctx_t *c, const uint8_t *p, size_t n) {
  c->len += n;
  while (n) {
    size_t k = 64 - c->fill; if (k > n) k = n;
    memcpy(c->buf + c->fill, p, k); c->fill += k; p += k; n -= k;
    if (c->fill == 64) { block(c, c->buf); c->fill = 0; }
  }
}
int main(void) { ctx_t c = {{1,2,3,4,5,6,7,8},0,{0},0}; uint8_t d[1000]; for (int i = 0; i < 1000; i++) d[i] = (uint8_t)i; update(&c, d, sizeof d); printf("%08x\n", c.state[0]); return 0; }
