/* root ADR 0688 I2: the real macOS boundary denies owned file and socket use. */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <spawn.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/wait.h>
#include <unistd.h>

void golem_specimen_prepare(void);
int golem_specimen_isolate(void);

static int exercise(const char *input, const char *output, int inherited,
                    struct sockaddr_in listener)
{
    golem_specimen_prepare();
    if (fcntl(inherited, F_GETFD) != -1 || errno != EBADF) return 10;
    if (!golem_specimen_isolate()) return 11;

    if (open(input, O_RDONLY) != -1 || errno != EPERM) return 12;
    if (open(output, O_CREAT | O_EXCL | O_WRONLY, 0600) != -1 || errno != EPERM)
        return 13;

    int sock = socket(AF_INET, SOCK_STREAM, 0);
    if (sock >= 0) {
        if (connect(sock, (struct sockaddr *)&listener, sizeof listener) != -1 ||
            errno != EPERM) return 14;
        const struct sockaddr_in local = {
            .sin_len = sizeof local,
            .sin_family = AF_INET,
            .sin_addr = { .s_addr = htonl(INADDR_LOOPBACK) },
        };
        if (bind(sock, (const struct sockaddr *)&local, sizeof local) != -1 ||
            errno != EPERM) return 15;
        close(sock);
    } else if (errno != EPERM) {
        return 16;
    }

    pid_t child;
    char *const args[] = { "/usr/bin/true", NULL };
    if (posix_spawn(&child, args[0], NULL, NULL, args, NULL) != EPERM) return 17;
    return 0;
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    const int canary = open(argv[1], O_RDONLY);
    if (canary < 0) return 3;
    const int inherited = fcntl(canary, F_DUPFD, 42);
    close(canary);
    if (inherited < 0) return 4;

    /* Keep a real loopback listener open in the parent. Connection failure in
     * the sandbox must be EPERM, not an error from an absent listener. */
    const int server = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr = {
        .sin_len = sizeof addr,
        .sin_family = AF_INET,
        .sin_addr = { .s_addr = htonl(INADDR_LOOPBACK) },
    };
    socklen_t len = sizeof addr;
    if (server < 0 || bind(server, (struct sockaddr *)&addr, len) != 0 ||
        listen(server, 1) != 0 ||
        getsockname(server, (struct sockaddr *)&addr, &len) != 0) return 5;

    const pid_t child = fork();
    if (child < 0) return 6;
    if (child == 0) _exit(exercise(argv[1], argv[2], inherited, addr));
    int status = 0;
    if (waitpid(child, &status, 0) != child || !WIFEXITED(status)) return 7;
    close(server);
    close(inherited);

    if (WEXITSTATUS(status)) {
        fprintf(stderr, "specimen boundary check %d failed\n", WEXITSTATUS(status));
        return WEXITSTATUS(status);
    }
    return 0;
}
