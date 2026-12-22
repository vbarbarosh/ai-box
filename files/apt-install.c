// apt-install: Ubuntu's packages for the box's user, installed as root.
//
//     apt-install <package>...
//
// It is the box's one way to root, so it takes package names and nothing
// else: no option, file, version or release reaches apt-get, and nothing of
// the caller's environment either -- APT_CONFIG alone would hand apt-get a
// hook to run as root. Then, as root, with a fixed environment:
//
//     apt-get update
//     apt-get install -y --no-install-recommends <package>...
//
// C, because Linux ignores the setuid bit on a script. The Dockerfile builds
// it and sets the bit; what it installs lasts until the box ends.

#define _GNU_SOURCE
#include <ctype.h>
#include <fcntl.h>
#include <grp.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#define APT_GET "/usr/bin/apt-get"
#define PACKAGES_MAX 64
#define PACKAGE_NAME_LENGTH_MAX 128
#define PROXY_VALUE_LENGTH_MAX 2048

static const char USAGE[] =
    "usage: apt-install <package>...\n"
    "Installs Ubuntu's packages in this box, as root: apt-get update, then\n"
    "apt-get install -y --no-install-recommends. Package names only: no\n"
    "options, files or versions. What it installs lasts until the box ends.\n";

// The way out bin/run gives a box (PROXY) is the only part of the caller's
// environment that reaches apt-get: its downloads are checked against
// Ubuntu's signatures wherever they come from.
static const char *const PROXY_NAMES[] = {
    "http_proxy", "https_proxy", "no_proxy",
    "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY",
};
#define PROXY_NAMES_COUNT (sizeof(PROXY_NAMES) / sizeof(PROXY_NAMES[0]))

// A Debian package name: lowercase letters, digits, + - and ., two
// characters at least, a letter or digit first. A name ending in - is
// refused: apt-get install reads "name-" as "remove name".
static int check_package_name(const char *name)
{
    size_t length = strlen(name);
    if (length < 2 || length > PACKAGE_NAME_LENGTH_MAX) {
        return 0;
    }
    if (!islower((unsigned char) name[0]) && !isdigit((unsigned char) name[0])) {
        return 0;
    }
    if (name[length - 1] == '-') {
        return 0;
    }
    for (size_t i = 0; i < length; i++) {
        unsigned char c = name[i];
        if (!islower(c) && !isdigit(c) && c != '+' && c != '-' && c != '.') {
            return 0;
        }
    }
    return 1;
}

// A proxy is a URL: printable, no spaces, of a sane length.
static int check_proxy_value(const char *value)
{
    size_t length = strlen(value);
    if (length == 0 || length > PROXY_VALUE_LENGTH_MAX) {
        return 0;
    }
    for (size_t i = 0; i < length; i++) {
        unsigned char c = value[i];
        if (c < 0x21 || c > 0x7e) {
            return 0;
        }
    }
    return 1;
}

// What the caller typed goes back to their terminal: never its control
// characters.
static void write_printable(FILE *file, const char *text)
{
    for (size_t i = 0; text[i] != '\0'; i++) {
        unsigned char c = text[i];
        fputc(isprint(c) ? c : '?', file);
    }
}

static int run_apt_get(char *const args[])
{
    pid_t pid = fork();
    if (pid == -1) {
        return -1;
    }
    if (pid == 0) {
        execv(APT_GET, args);
        _exit(127);
    }
    int status;
    if (waitpid(pid, &status, 0) == -1) {
        return -1;
    }
    return status;
}

int main(int argc, char *argv[])
{
    // Started with stdin, stdout or stderr closed, the next file apt-get
    // opens as root would take that number, and its output would land in
    // that file.
    for (int fd = 0; fd <= 2; fd++) {
        if (fcntl(fd, F_GETFD) == -1 && open("/dev/null", O_RDWR) != fd) {
            return 1;
        }
    }

    if (argc == 2 && (strcmp(argv[1], "-h") == 0 || strcmp(argv[1], "--help") == 0)) {
        fputs(USAGE, stdout);
        return 0;
    }
    if (argc < 2) {
        fputs(USAGE, stderr);
        return 1;
    }
    if (argc - 1 > PACKAGES_MAX) {
        fprintf(stderr, "apt-install: %d packages at most in one call\n", PACKAGES_MAX);
        return 1;
    }
    for (int i = 1; i < argc; i++) {
        if (!check_package_name(argv[i])) {
            fputs("apt-install: not a package name: ", stderr);
            write_printable(stderr, argv[i]);
            fputs("\n", stderr);
            fputs(USAGE, stderr);
            return 1;
        }
    }
    if (geteuid() != 0) {
        fputs("apt-install: not setuid root here, so it cannot install\n", stderr);
        return 1;
    }

    // The caller's environment is dropped whole, after the proxy is taken
    // out of it.
    char *proxy_values[PROXY_NAMES_COUNT] = {0};
    for (size_t i = 0; i < PROXY_NAMES_COUNT; i++) {
        const char *value = getenv(PROXY_NAMES[i]);
        if (value == NULL) {
            continue;
        }
        if (!check_proxy_value(value)) {
            fprintf(stderr, "apt-install: %s left out: not a plain URL\n", PROXY_NAMES[i]);
            continue;
        }
        proxy_values[i] = strdup(value);
        if (proxy_values[i] == NULL) {
            return 1;
        }
    }
    if (clearenv() != 0) {
        fputs("apt-install: cannot clear the environment\n", stderr);
        return 1;
    }
    if (setenv("PATH", "/usr/sbin:/usr/bin:/sbin:/bin", 1) != 0
        || setenv("HOME", "/root", 1) != 0
        || setenv("LANG", "C.UTF-8", 1) != 0
        || setenv("DEBIAN_FRONTEND", "noninteractive", 1) != 0) {
        return 1;
    }
    for (size_t i = 0; i < PROXY_NAMES_COUNT; i++) {
        if (proxy_values[i] != NULL && setenv(PROXY_NAMES[i], proxy_values[i], 1) != 0) {
            return 1;
        }
    }

    // Root through and through, so nothing apt-get starts runs as the caller
    // or in the caller's groups.
    if (setgroups(0, NULL) != 0 || setresgid(0, 0, 0) != 0 || setresuid(0, 0, 0) != 0) {
        perror("apt-install: becoming root");
        return 1;
    }
    umask(022);
    if (chdir("/") != 0) {
        perror("apt-install: /");
        return 1;
    }

    // The image keeps no package lists. A failed update is said and the
    // install still tried: the lists it did fetch may hold the package.
    char *update_args[] = {"apt-get", "-q", "-o", "Acquire::Languages=none", "update", NULL};
    if (run_apt_get(update_args) != 0) {
        fputs("apt-install: apt-get update failed; installing from the lists there are\n", stderr);
    }

    // Pattern-Only: a name that no package has is an error. Without it apt-get
    // takes the dot in node.js for a pattern and installs all that matches.
    char *install_args[9 + PACKAGES_MAX + 1] = {
        "apt-get", "-q", "-y", "--no-install-recommends", "-o", "DPkg::Lock::Timeout=120",
        "-o", "APT::Cmd::Pattern-Only=true", "install",
    };
    for (int i = 1; i < argc; i++) {
        install_args[8 + i] = argv[i];
    }
    install_args[8 + argc] = NULL;
    execv(APT_GET, install_args);
    perror("apt-install: " APT_GET);
    return 1;
}
