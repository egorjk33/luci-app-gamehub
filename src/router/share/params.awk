function ports(s, a,n,k,p,j) {
 n=split(s,a,","); if(!n||n>16)return 0
 for(j=1;j<=n;j++){
  k=split(a[j],p,"-")
  if(k<1||k>2||p[1]!~/^[1-9][0-9]*$/||p[1]+0>65535)return 0
  if(k==2&&(p[2]!~/^[1-9][0-9]*$/||p[2]+0>65535||p[1]+0>p[2]+0))return 0
 }
 return 1
}
function nets(s, a,n,k,p,j,v,l) {
 if (s=="-")return 1
 n=split(s,a,","); if(!n||n>32)return 0
 for(j=1;j<=n;j++){
  k=split(a[j],p,"/")
  if(k<1||k>2||split(p[1],v,".")!=4)return 0
  if(k==2&&(p[2]!~/^[1-9][0-9]*$/||p[2]+0>32))return 0
  for(l=1;l<5;l++) if(v[l]!~/^(0|[1-9][0-9]?[0-9]?)$/||v[l]+0>255)return 0
 }
 return 1
}
{
 if(NF!=8 || $2!~/^(off|both|tcp|udp)$/ || $3!~/^(none|loaded|any|own)$/)exit 1
 if(($3=="none"&&$2!="off")||($3=="own"&&$6=="-"))exit 1
 if(!ports($4)||!ports($5)||!nets($6)||!nets($7))exit 1
 if ($8!="-"){
  n=split($8,a,","); if(n>24)exit 1
  for(j=1;j<=n;j++) if(a[j]!~/^[a-z0-9][a-z0-9.-]*\.[a-z0-9-]+$/||length(a[j])>200)exit 1
 }
}
