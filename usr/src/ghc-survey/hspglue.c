/* Glue between the nhc98 runtime and the C parser (ghc 3.02's hsclink.c):
   hsclink.c expects GHC's prog_argc/prog_argv; nhc98 keeps Argc/Argv. */
extern int Argc;
extern char **Argv;
extern void *hspmain(void);
long prog_argc;
char **prog_argv;
void *hsp_run(void) { prog_argc = Argc; prog_argv = Argv; return hspmain(); }
