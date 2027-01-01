/* not in libti99ALL; the setup puts it into the library */
int strncmp(const char *a, const char *b, int n)
{
    for (; n > 0; --n, ++a, ++b)
        if (*a != *b || !*a)
            return (unsigned char)*a - (unsigned char)*b;
    return 0;
}
