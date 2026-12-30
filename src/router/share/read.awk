# Read a subset of data fields. Never run Windows commands or Lua from profiles.
BEGIN {
 key["Domain Quic"]="qu"; key["Discord Voice"]="voice"; key["Discord Media"]="dm"; key["Youtube"]="yt"
 key["Googlevideo"]="gv"; key["Domain TLS"]="tls"; key["IP Quic"]="iq"; key["IP TLS"]="it"
 key["GameFilter TCP"]="gt"; key["GameFilter UDP"]="gu"
}
{ sub(/\r$/,""); sub(/ *\^$/,""); sub(/[ ]+$/,"") }
/^--name="/ { split($0,name,"\""); k=key[name[2]]; next }
/^--new/ { k=""; next }
!k {next}
/^--(payload|out-range|lua-desync)=/ {
 if (k!="gt" && $0=="--lua-desync=syndata") next
 if ($0 !~ /^--(lua-desync=(fake|multisplit|multidisorder|hostfakesplit|fakedsplit|send|udplen|syndata|quic_upgrade)(:[0-9A-Za-z_,.:=+-]+)?|payload=[a-z_,]+|out-range=(-n[1-6]|a))$/ || length($0)>600) exit 2
 n=split($0,v,":")
 for(i=2;i<=n;i++){
  if(v[i] !~ /^(blob|dir|host|increment|ip_id|max|midhost|min|nofake4|pattern|payload|pos|repeats|seqovl|seqovl_pattern|tcp_ack|tcp_md5|tcp_seq|tcp_ts|tcp_ts_up|tls_mod)(=[a-zA-Z0-9.,_+=-]+)?$/)exit 3
  if(v[i]~/^repeats=/ && v[i]!~/^repeats=([1-9]|1[0-6])$/)exit 4
  if(v[i]~/^(blob|pattern|seqovl_pattern)=/ && v[i]!~/=(ACTIVE_DISCORD|ACTIVE_GAME|quic_google2?|quic_google3|zero4|zero256|tls_4pda|quic_rutube|quic_4pda|fake_default_tls|tls_sochi_park|stun2?|tls_sferum|tls_google[23]?)$/)exit 5
 }
 a[k]=a[k]" "$0
 if(length(a[k])>2400)exit 6
}
END {
 for(j in key){s=key[j]; if(s=="")continue
  if(a[s]!=""){if(!index(a[s],"--lua-desync="))exit 7; print s a[s]}
  else if(s!="gv" && s!="yt" && s!="dm" && s!="it")exit 8
 }
}
