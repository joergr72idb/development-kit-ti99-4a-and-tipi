/* memset for libti99ALL, in place of its own: the same bug as in crt/str_memcpy.c. With an even address and an odd
 * length the library's one leaves the last byte as it was. */
void *memset(void *dest, int src, int cnt)
{
    unsigned char *d = dest;
    unsigned int two = (src & 0xFF) << 8 | (src & 0xFF);

    if (!((unsigned int)d & 1))
        for (; cnt > 1; cnt -= 2, d += 2)
            *(unsigned int *)d = two;
    for (; cnt > 0; --cnt)
        *d++ = src;
    return dest;
}
