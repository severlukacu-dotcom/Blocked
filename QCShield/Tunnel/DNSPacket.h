#ifndef QC_DNS_PACKET_H
#define QC_DNS_PACKET_H
#include <stdint.h>
#include <stddef.h>

// This interface handles IPv4/UDP transport. A question can be for A, AAAA,
// HTTPS or any other IN record. Byte offsets refer to the original datagram.
typedef struct {
    size_t dns_start;
    size_t question_end;
    char name[254];
} QCQuestion;

int qc_parse(const uint8_t *packet, size_t count, QCQuestion *out);
const char *qc_hostname(const QCQuestion *q);
int qc_matches(const char *host, const char *rule, int include_children);
int qc_belongs(const char *host, const char *zone);
size_t qc_clean_query(const uint8_t *packet, size_t count, uint8_t *output, size_t capacity);
size_t qc_reply(const uint8_t *packet, size_t count, unsigned int rcode,
                const uint8_t *answer, size_t answer_size,
                uint8_t *output, size_t capacity);
#endif
