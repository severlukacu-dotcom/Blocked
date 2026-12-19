#include "DNSPacket.h"
#include <string.h>

static uint16_t get16(const uint8_t *p) {
    return (uint16_t)((p[0] << 8) | p[1]);
}
static void put16(uint8_t *p, uint16_t value) {
    p[0] = (uint8_t)(value >> 8);
    p[1] = (uint8_t)value;
}
static uint32_t add_words(uint32_t s, const uint8_t *p, size_t n) {
    while (n >= 2) {
        s += get16(p);
        n -= 2;
        p += 2;
    }
    if (n) s += (uint32_t)p[0] << 8;
    return s;
}
static uint16_t finish(uint32_t s) {
    while (s >> 16) s = (s & 0xffff) + (s >> 16);
    return (uint16_t)~s;
}

// Permit only one standard, uncompressed question. Reject embedded dots and
// NULs inside labels, which would otherwise change the policy comparison.
static int question(const uint8_t *dns, size_t n, QCQuestion *q) {
    if (n < 17 || get16(dns + 4) != 1 || (dns[2] & 0x78)) return 0;
    size_t i = 12, length = 0;
    while (i < n) {
        uint8_t label = dns[i++];
        if (!label) {
            if (!length || n - i < 4 || get16(dns + i + 2) != 1) return 0;
            q->name[length] = '\0';
            q->question_end = i + 4;
            return 1;
        }
        if (label > 63 || label > n - i) return 0;
        if (length + (length != 0) + label >= sizeof(q->name)) return 0;
        if (length) q->name[length++] = '.';
        for (unsigned j = 0; j < label; j++) {
            uint8_t c = dns[i++];
            if (c < 33 || c > 126 || c == '.' || c == '\\') return 0;
            if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
            q->name[length++] = (char)c;
        }
    }
    return 0;
}

int qc_parse(const uint8_t *p, size_t n, QCQuestion *q) {
    static const uint8_t server[4] = {192, 0, 2, 53};
    if (!p || !q || n < 28 || n > 65535 || (p[0] >> 4) != 4) return 0;
    const size_t ip = (p[0] & 15u) * 4u;
    if (ip < 20 || ip + 8 > n || get16(p + 2) != n || p[9] != 17 ||
        (get16(p + 6) & 0x3fff) || memcmp(p + 16, server, 4)) return 0;
    if (get16(p + ip) == 0 || get16(p + ip + 2) != 53 ||
        get16(p + ip + 4) != n - ip) return 0;
    q->dns_start = ip + 8;
    const uint8_t *dns = p + q->dns_start;
    if (n - q->dns_start < 12 || (dns[2] & 0x82) || get16(dns + 6) ||
        get16(dns + 8) || !question(dns, n - q->dns_start, q)) return 0;
    q->question_end += q->dns_start;
    return 1;
}

const char *qc_hostname(const QCQuestion *q) { return q->name; }

int qc_belongs(const char *host, const char *zone) {
    if (!host || !zone || !*zone) return 0;
    const size_t h = strlen(host), z = strlen(zone);
    return h >= z && (h == z || host[h-z-1] == '.') && !strcmp(host+h-z, zone);
}
int qc_matches(const char *host, const char *rule, int include_children) {
    return qc_belongs(host, rule) && (include_children || !strcmp(host, rule));
}

// Forward only the question, without the transaction ID, EDNS options or
// additional records. The HTTP exchange associates an answer with its query.
size_t qc_clean_query(const uint8_t *p, size_t n, uint8_t *out, size_t cap) {
    QCQuestion q;
    if (!out || !qc_parse(p, n, &q)) return 0;
    size_t len = q.question_end - q.dns_start;
    if (len > cap) return 0;
    memset(out, 0, 12);
    out[2] = 1;
    out[5] = 1;
    memcpy(out + 12, p + q.dns_start + 12, len - 12);
    return len;
}

// answer == NULL generates a local negative answer. A DoH answer must echo
// the question, type, class and upstream ID before it can be reinjected.
size_t qc_reply(const uint8_t *p, size_t n, unsigned int rcode,
                const uint8_t *answer, size_t an, uint8_t *out, size_t cap) {
    QCQuestion q, remote;
    if (!out || !qc_parse(p, n, &q) || rcode > 15) return 0;
    const uint8_t *request = p + q.dns_start;
    const size_t qlen = q.question_end - q.dns_start;
    if (answer) {
        if (an > 65507 || an < 17 || !(answer[2] & 0x80) || get16(answer) ||
            !question(answer, an, &remote) || strcmp(remote.name, q.name) ||
            memcmp(answer + remote.question_end - 4, request + qlen - 4, 4)) return 0;
    }
    const size_t len = answer ? an : qlen;
    const size_t total = len + 28;
    if (cap < total) return 0;
    memset(out, 0, 28);
    out[0] = 0x45;
    put16(out + 2, (uint16_t)total);
    out[8] = 64;
    out[9] = 17;
    memcpy(out + 12, p + 16, 4);
    memcpy(out + 16, p + 12, 4);
    put16(out + 10, finish(add_words(0, out, 20)));
    uint8_t *udp = out + 20, *dns = out + 28;
    put16(udp, 53);
    memcpy(udp + 2, p + q.dns_start - 8, 2);
    put16(udp + 4, (uint16_t)(len + 8));
    if (answer) {
        memcpy(dns, answer, len);
        memcpy(dns, request, 2);
    } else {
        memcpy(dns, request, qlen);
        dns[2] = 0x80 | (request[2] & 1);
        dns[3] = (uint8_t)(0x80 | (request[3] & 0x10) | rcode);
        memset(dns + 6, 0, 6);
    }
    uint32_t sum = add_words((uint32_t)(17 + len + 8), out + 12, 8);
    uint16_t check = finish(add_words(sum, udp, len + 8));
    put16(udp + 6, check ? check : 0xffff);
    return total;
}
