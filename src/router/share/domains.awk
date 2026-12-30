{sub(/\r$/,"")}
!NF||/^#/ {next}
length($0)>253 || !/^\^?[a-zA-Z0-9_.-]+$/ {exit 1}
{print;n++}
END {if(n<5 || n>10000) exit 2}
