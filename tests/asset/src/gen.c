#include <direct.h>
const char* u_a(void);
const char* u_b(void);
/* gen <input> <entry> <run log>: copies the input into <entry>/out/Demo.hky stamped with GEN_VERSION, writes a tree
   beside it, and appends one line to the run log so the test can count generations. */
int main(int argc, char** argv) {
    if (argc != 4) return 2;
    char path[1024], line[256];
    FILE* in = fopen(argv[1], "rb");
    if (!in) return 3;
    snprintf(path, sizeof path, "%s/out", argv[2]);
    _mkdir(path);
    snprintf(path, sizeof path, "%s/out/Demo.hky", argv[2]);
    FILE* out = fopen(path, "wb");
    if (!out) return 4;
    fprintf(out, "%s %s%s\n", GEN_VERSION, u_a(), u_b());
    size_t n;
    while ((n = fread(line, 1, sizeof line, in)) > 0) fwrite(line, 1, n, out);
    fclose(in);
    fclose(out);
    snprintf(path, sizeof path, "%s/tree", argv[2]);
    _mkdir(path);
    snprintf(path, sizeof path, "%s/tree/unit.yaml", argv[2]);
    out = fopen(path, "wb");
    if (!out) return 5;
    fprintf(out, "version: %s\n", GEN_VERSION);
    fclose(out);
    /* Skyrim names bone files like this: brackets must survive CMake's lists. */
    snprintf(path, sizeof path, "%s/tree/Head [Jaw].yaml", argv[2]);
    out = fopen(path, "wb");
    if (!out) return 7;
    fclose(out);
    FILE* log = fopen(argv[3], "ab");
    if (!log) return 6;
    fprintf(log, "%s\n", argv[2]);
    fclose(log);
    return 0;
}
