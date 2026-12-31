/* Test for memcpy, memmove and memset, see README.md in this folder. Shows the number of wrong cases. */
#include <conio.h>
#include <string.h>
#include <vdp.h>
static unsigned char a[40] __attribute__((aligned(2))),b[40] __attribute__((aligned(2))),w[40];
static const int val[4]={99,0x141,-2,0};
int main(void){ int n,s,d,k,v,runs=0,bad[2]={0,0},ms[4]={0,0,0,0}; set_text(); charsetlc(); clrscr();
for(n=0;n<14;++n)for(s=0;s<10;++s)for(d=0;d<10;++d){ ++runs;
 for(k=0;k<40;++k)a[k]=b[k]=k+1;
 memcpy(b+d,a+s,n); for(k=0;k<40;++k)if(b[k]!=((k>=d&&k<d+n)?a[s+k-d]:k+1)){++bad[0];break;}
 for(k=0;k<40;++k)w[k]=k+1;
 for(k=0;k<n;++k)w[d+k]=s+k+1;
 memmove(a+d,a+s,n); for(k=0;k<40;++k)if(a[k]!=w[k]){++bad[1];break;}
 if(s==0)for(v=0;v<4;++v){for(k=0;k<40;++k)a[k]=k+1; memset(a+d,val[v],n); for(k=0;k<40;++k)if(a[k]!=((k>=d&&k<d+n)?(unsigned char)val[v]:k+1)){++ms[v];break;}}
}
gotoxy(1,1);cprintf("%d runs",runs);
gotoxy(1,2);cprintf("wrong memcpy %d memmove %d",bad[0],bad[1]);
gotoxy(1,3);cprintf("memset of 140: 99 %d",ms[0]);
gotoxy(1,4);cprintf("0x141 %d  -2 %d  0 %d",ms[1],ms[2],ms[3]);
gotoxy(1,5);cprintf("done");for(;;);}
