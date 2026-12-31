/* The first program: text, some arithmetic, then it shows the keys you press. */
#include <conio.h>
#include <vdp.h>

int main(void)
{
    unsigned long sum = 0;
    unsigned int i, n = 0;
    unsigned char k;

    set_text();                             /* 40 columns, 24 rows */
    charsetlc();                            /* with small letters */
    VDP_SET_REGISTER(VDP_REG_COL, COLOR_WHITE << 4 | COLOR_DKBLUE);
    clrscr();
    for (i = 1; i <= 1000; ++i)
        sum += i;
    gotoxy(2, 1);
    cputs("Hello from the TI-99/4A!");
    gotoxy(2, 3);
    cprintf("1 + 2 + ... + 1000 = %u x 100", (unsigned int)(sum / 100));
    gotoxy(2, 5);
    cputs("Press keys:");
    for (;;) {
        k = cgetc();
        gotoxy(2 + n % 36, 7 + n / 36 % 16);
        cputc(k >= ' ' && k < 127 ? k : '*');
        ++n;
    }
    return 0;
}
