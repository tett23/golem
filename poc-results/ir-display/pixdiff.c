#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dirent.h>
static int cmp(const void*a,const void*b){return strcmp(*(char**)a,*(char**)b);}
static char*rd(const char*d,const char*f,long*n){char p[2048];snprintf(p,2048,"%s/%s",d,f);FILE*h=fopen(p,"rb");if(!h)return 0;fseek(h,0,2);*n=ftell(h);rewind(h);char*b=malloc(*n);fread(b,1,*n,h);fclose(h);return b;}
int main(int c,char**v){DIR*d=opendir(v[1]);struct dirent*e;char*l[4096];int n=0;while((e=readdir(d)))if(e->d_name[0]!='.')l[n++]=strdup(e->d_name);qsort(l,n,sizeof*l,cmp);long h[256]={0};int bad=0,first=-1;
for(int i=0;i<n;i++){long a,b;unsigned char*x=(void*)rd(v[1],l[i],&a),*y=(void*)rd(v[2],l[i],&b);if(!y||a!=b){printf("missing or size %s\n",l[i]);bad++;continue;}if(memcmp(x,y,a)){bad++;if(first<0)first=i;for(long j=0;j<a;j++)h[abs(x[j]-y[j])]++;}free(x);free(y);}
long s=0,big=0;int m=0;for(int i=1;i<256;i++)if(h[i]){s+=h[i];m=i;if(i>4)big+=h[i];}
printf("pages %d different %d (first %s), samples different %ld, of 1: %ld 2: %ld 3-4: %ld over 4: %ld, max %d\n",n,bad,first<0?"-":l[first],s,h[1],h[2],h[3]+h[4],big,m);}
