#include <stdbool.h>
#include <stdio.h>

bool ism_smoke_everparse_header(void);
bool ism_smoke_shell_scaffold(void);
bool ism_smoke_msquic_adapter(void);
bool ism_smoke_msquic_runtime(void);
bool ism_smoke_event_queue(void);
bool ism_smoke_proof_audit(void);

int main(void)
{
  if (!ism_smoke_everparse_header() || !ism_smoke_shell_scaffold() ||
      !ism_smoke_msquic_adapter() || !ism_smoke_msquic_runtime() ||
      !ism_smoke_event_queue() || !ism_smoke_proof_audit()) return 1;
  puts("Independent runtime smoke tests passed.");
  return 0;
}
