/*
 * Destroying the last libwebsockets context must not break OpenSSL for the
 * rest of the process. seaf-daemon does exactly that on every notification
 * reconnect; with libwebsockets 4.5.3-4.5.8 syncing then stops and the daemon
 * segfaults. See the libwebsockets override in nix/components.nix.
 *
 * Run by `nix build .#lws-openssl-test`. A crash or non-zero exit is a failure.
 */
#include <libwebsockets.h>
#include <openssl/err.h>
#include <openssl/ssl.h>
#include <stdio.h>
#include <string.h>

static const struct lws_protocols protocols[] = {
    { "test", lws_callback_http_dummy, 0, 0, 0, NULL, 0 },
    { NULL, NULL, 0, 0, 0, NULL, 0 }
};

/* What libcurl does for each new HTTPS connection. */
static int openssl_works (const char *when)
{
    char buf[256];
    SSL_CTX *ctx = SSL_CTX_new (TLS_client_method ());

    printf ("%s: SSL_CTX_new %s\n", when, ctx ? "ok" : "FAILED");
    ERR_error_string_n (ERR_PACK (ERR_LIB_SSL, 0, SSL_R_CERTIFICATE_VERIFY_FAILED),
                        buf, sizeof buf);
    printf ("%s: error lookup ok\n", when);
    SSL_CTX_free (ctx);
    return ctx != NULL;
}

int main (void)
{
    int round;

    setvbuf (stdout, NULL, _IONBF, 0);
    printf ("libwebsockets %s\n", lws_get_library_version ());

    /* Two rounds: the daemon also has to be able to reconnect again. */
    for (round = 1; round <= 2; round++) {
        struct lws_context_creation_info info;
        struct lws_context *context;

        memset (&info, 0, sizeof info);
        info.port = CONTEXT_PORT_NO_LISTEN;
        info.protocols = protocols;
        info.options = LWS_SERVER_OPTION_DO_SSL_GLOBAL_INIT;

        context = lws_create_context (&info);
        if (!context) {
            printf ("lws_create_context failed\n");
            return 1;
        }
        if (!openssl_works ("before destroy"))
            return 1;
        lws_context_destroy (context);
        if (!openssl_works ("after destroy"))
            return 1;
    }
    return 0;
}
