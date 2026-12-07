#include <netdb.h>
#include <sys/socket.h>

int main(void) {
    struct addrinfo *info = 0;
    int descriptor = socket(AF_INET, SOCK_STREAM, 0);
    getaddrinfo("localhost", "80", 0, &info);
    return connect(descriptor, info ? info->ai_addr : 0, info ? info->ai_addrlen : 0);
}
