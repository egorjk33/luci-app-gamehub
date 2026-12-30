{ sub(/\r$/,"") }
!NF || /^#/ || /:/ {next}
{
 if($0!~/^[0-9.]+(\/[0-9]+)?$/ || length($0)>18)exit 2
 if(split($0,a,"/")==2 && (a[2]+0<8 || a[2]+0>32))exit 2
 if(split(a[1],b,".")!=4)exit 2
 for(i=1;i<=4;i++)if(b[i]==""||b[i]+0>255||length(b[i])>3)exit 2
 print; n++
}
END { if(n<1000||n>65000)exit 3 }
