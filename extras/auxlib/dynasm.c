/* Optional compile-time encoder for asm!. No executable memory is needed here. */
#define DASM_CHECKS
#include "dasm_proto.h"
#if defined(__x86_64__)
#include "dasm_x86.h"
#elif defined(__aarch64__)
#include "dasm_arm64.h"
#else
#error "asm! requires x64 or arm64"
#endif

int tl_dasm_version(void) { return DASM_VERSION; }

/* Only static instruction operands and local labels are accepted by the
 * frontend. Each put therefore takes a single action-list offset. */
int tl_dasm_encode(const void *actions, const int *offsets, int count,
                   unsigned char **code, size_t *size)
{
   dasm_State *state;
   dasm_init(&state, 1);
   dasm_setupglobal(&state, NULL, 0);
   dasm_setup(&state, actions);
   for (int i = 0; i < count; i++)
      dasm_put(&state, offsets[i]);

   int status = dasm_checkstep(&state, 0);
   if (!status)
      status = dasm_link(&state, size);
   if (!status && *size) {
      *code = malloc(*size);
      status = *code ? dasm_encode(&state, *code) : DASM_S_NOMEM;
   }
   dasm_free(&state);
   return status;
}

void tl_dasm_free(void *code) { free(code); }
