/* Run a command tree (following fork/vfork/clone/exec) in which every brk() returns the
   requested address exactly, as 1990s Linux kernels did.  For libc5 binaries on modern kernels. */
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <sys/ptrace.h>
#include <sys/wait.h>
#include <sys/user.h>
#include <signal.h>
#include <errno.h>
#define SYS_BRK 45
#define MAXP 4096
static long reqs[MAXP]; static char insys[MAXP]; static char known[MAXP];
static int slot(pid_t p) { return p % MAXP; }
int main(int argc, char **argv) {
  pid_t root = fork();
  if (root == 0) { ptrace(PTRACE_TRACEME, 0, 0, 0); raise(SIGSTOP); execv(argv[1], argv + 1); perror("exec"); _exit(127); }
  int st; waitpid(root, &st, 0);
  ptrace(PTRACE_SETOPTIONS, root, 0, PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL | PTRACE_O_TRACEFORK | PTRACE_O_TRACEVFORK | PTRACE_O_TRACECLONE | PTRACE_O_TRACEEXEC);
  known[slot(root)] = 1;
  ptrace(PTRACE_SYSCALL, root, 0, 0);
  int rootstatus = 0;
  for (;;) {
    pid_t p = waitpid(-1, &st, __WALL);
    if (p < 0) { if (errno == EINTR) continue; break; }
    int s = slot(p);
    if (WIFEXITED(st) || WIFSIGNALED(st)) {
      known[s] = 0; insys[s] = 0;
      if (p == root) { rootstatus = WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st); break; }
      continue;
    }
    if (!WIFSTOPPED(st)) continue;
    int sig = WSTOPSIG(st), deliver = 0;
    int ev = st >> 16;
    if (!known[s]) { known[s] = 1; insys[s] = 0; /* new child auto-attached */ }
    if (sig == (SIGTRAP | 0x80)) {
      struct user_regs_struct r; ptrace(PTRACE_GETREGS, p, 0, &r);
      if (!insys[s]) { insys[s] = 1; reqs[s] = (r.orig_eax == SYS_BRK) ? (long)r.ebx : -1; }
        if (r.orig_eax == 136 && (unsigned long)r.ebx != 0xffffffffUL) { r.ebx |= 0x0040000; ptrace(PTRACE_SETREGS, p, 0, &r); }
      else { insys[s] = 0;
        if (getenv("BRKDEBUG") && reqs[s] != -1) fprintf(stderr,"[%d] brk(%lx)=%lx\n",(int)p,reqs[s],(long)r.eax);
        if (reqs[s] > 0 && (long)r.eax >= reqs[s] && (unsigned long)r.eax < 0xfffff000UL) { r.eax = reqs[s]; ptrace(PTRACE_SETREGS, p, 0, &r); } }
    } else if (sig == SIGTRAP && ev) {
      ;
    } else if (sig == SIGSTOP || sig == SIGTRAP) { deliver = 0; }
    else deliver = sig;
    ptrace(PTRACE_SYSCALL, p, 0, (void*)(long)deliver);
  }
  return rootstatus;
}
