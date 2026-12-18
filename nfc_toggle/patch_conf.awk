# Generic NFC config patcher (port of CardEmulator 9.1.9 OooO0OO logic).
# Usage: awk -v card_id="AA:BB:CC:DD" -f patch_conf.awk input.conf
BEGIN {
  NOVAL = "__NO_VALUE_MARKER__"
  card_id = toupper(card_id)
  nu = split(card_id, uparts, ":")
  ulen = nu
  uid_comma = ""
  for (i = 1; i <= nu; i++) {
    uparts[i] = toupper(uparts[i])
    if (i > 1) uid_comma = uid_comma ","
    uid_comma = uid_comma uparts[i]
  }
  uid_colon = card_id

  n_f7949 = split("NXP_CORE_CONF CORE_CONF_PROP TMS_CORE_CONF NXP_NFC_PROFILE_EXTN NXP_CORE_RF_FIELD NXP_SE_CONF_ESE NXP_SE_CONF_SIM NXP_NFC_MERGE_RF_PARAMS", tmparr, " ")
  for (i = 1; i <= n_f7949; i++) f7949[i] = tmparr[i]
  n_f7950 = split("NXP_DEFAULT_SE DEFAULT_AID_ROUTE DEFAULT_ROUTE NXP_PRFD_TECH_SE DEFAULT_NFCF_ROUTE DEFAULT_OFFHOST_ROUTE DEFAULT_SYS_CODE_ROUTE NXP_CHECK_DEFAULT_PROTO_SE_ID DEFAULT_MIFARE_CLT_ROUTE DEFAULT_FELICA_CLT_ROUTE DEFAULT_ISODEP_ROUTE DEFAULT_TECH_ABF_ROUTE DEFAULT_DESFIRE_ROUTE", tmparr, " ")
  for (i = 1; i <= n_f7950; i++) f7950[i] = tmparr[i]
  n_f7951 = split("NXP_CORE_CONF", tmparr, " ")
  for (i = 1; i <= n_f7951; i++) f7951[i] = tmparr[i]
  nentries = 0
  nadd = 0
}
{ lines[NR] = $0 }
END {
  # ---- parse entries (properties-like, multi-line { ... }) ----
  i = 1
  while (i <= NR) {
    line = lines[i]
    if (match(line, /^[A-Za-z0-9_.-]+[ \t]*=/)) {
      key = line
      sub(/[ \t]*=.*/, "", key)
      raw = line
      sub(/^[A-Za-z0-9_.-]+[ \t]*=[ \t]*/, "", raw)
      start = i
      j = i
      if (index(raw, "{") > 0 && index(raw, "}") == 0) {
        while (j < NR) {
          j++
          raw = raw "\n" lines[j]
          if (index(lines[j], "}") > 0) break
        }
      }
      nentries++
      ekey[nentries] = key
      estart[nentries] = start
      eend[nentries] = j
      eval[nentries] = raw
      startIdx[start] = nentries
      i = j + 1
      continue
    }
    i++
  }

  # ---- compute modified values ----
  v = getval("NFA_DM_START_UP_CFG")
  if (v != NOVAL) {
    newval["NFA_DM_START_UP_CFG"] = patchColon(v)
    hasnew["NFA_DM_START_UP_CFG"] = 1
  }
  for (k = 1; k <= n_f7949; k++) {
    key = f7949[k]
    v = getval(key)
    if (v != NOVAL) {
      nv = patchComma(v)
      if (nv != norm(v) || key == "NXP_CORE_CONF") {
        newval[key] = nv
        hasnew[key] = 1
      }
    }
  }
  for (k = 1; k <= n_f7951; k++) {
    key = f7951[k]
    cur = (hasnew[key] ? newval[key] : getval(key))
    if (cur != NOVAL) {
      nv = patchAtqa(cur)
      if (nv != norm(cur)) {
        newval[key] = nv
        hasnew[key] = 1
      }
    }
  }
  for (k = 1; k <= n_f7950; k++) {
    key = f7950[k]
    v = getval(key)
    if (v != NOVAL && trimws(v) != "") {
      newval[key] = "0x00"
      hasnew[key] = 1
      nadd++
      addkey[nadd] = key "_VALUE"
      addval[nadd] = trimws(v)
    }
  }

  # ---- last occurrence index for each key ----
  for (idx = 1; idx <= nentries; idx++) lastIdx[ekey[idx]] = idx

  # ---- render ----
  lc = 1
  while (lc <= NR) {
    if (lc in startIdx) {
      idx = startIdx[lc]
      key = ekey[idx]
      if (hasnew[key] && lastIdx[key] != idx) {
        lc = eend[idx] + 1
        continue
      }
      if (hasnew[key] && lastIdx[key] == idx) {
        out[++nout] = key "=" newval[key]
        lc = eend[idx] + 1
        continue
      }
      for (l = estart[idx]; l <= eend[idx]; l++) out[++nout] = lines[l]
      lc = eend[idx] + 1
      continue
    }
    out[++nout] = lines[lc]
    lc++
  }
  for (ai = 1; ai <= nadd; ai++) out[++nout] = addkey[ai] "=" addval[ai]

  for (i = 1; i <= nout; i++) print out[i]
}

function getval(key,   idx, v) {
  v = NOVAL
  for (idx = 1; idx <= nentries; idx++) {
    if (ekey[idx] == key) v = eval[idx]
  }
  return v
}

function hexval(ch,   c) {
  c = toupper(ch)
  return index("0123456789ABCDEF", c) - 1
}

function parsehex(s,   i, n) {
  n = 0
  for (i = 1; i <= length(s); i++) n = n * 16 + hexval(substr(s, i, 1))
  return n
}

function hex2(n) {
  return sprintf("%02X", n + 0)
}

function trimws(s) {
  sub(/^[ \t\r\n]+/, "", s)
  sub(/[ \t\r\n]+$/, "", s)
  return s
}

function norm(v) {
  gsub(/\r/, "", v)
  gsub(/\n/, "", v)
  sub(/^[ \t\r\n]+/, "", v)
  sub(/[ \t\r\n]+$/, "", v)
  gsub(/ /, "", v)
  return v
}

function replaceFirst(s, find, repl,   p) {
  p = index(s, find)
  if (p == 0) return s
  return substr(s, 1, p - 1) repl substr(s, p + length(find))
}

function lastIndexChar(s, ch,   p, i) {
  p = 0
  for (i = length(s); i >= 1; i--) {
    if (substr(s, i, 1) == ch) { p = i; break }
  }
  return p
}

function patchComma(v,   str3, pat, total, newtotal, rep1, cnt, newcnt, rep2, idx, lastval, sublen, piece) {
  v = norm(v)
  if (length(v) < 12) return v
  str3 = "33," hex2(ulen)
  pat = ""
  if (match(v, /33,0[047A]/)) pat = substr(v, RSTART, RLENGTH)
  if (pat == "") {
    total = substr(v, 8, 2)
    newtotal = hex2(parsehex(total) + ulen + 2)
    rep1 = replaceFirst(v, total, newtotal)
    cnt = substr(rep1, 11, 2)
    newcnt = hex2(parsehex(cnt) + 1)
    rep2 = replaceFirst(rep1, cnt, newcnt)
    idx = lastIndexChar(rep2, "}")
    if (idx == 0) return rep2
    return substr(rep2, 1, idx - 1) "," str3 "," uid_comma substr(rep2, idx)
  }
  idx = index(v, pat)
  lastval = hexval(substr(pat, length(pat), 1))
  total = substr(v, 8, 2)
  newtotal = hex2(parsehex(total) - lastval + ulen)
  rep1 = replaceFirst(v, total, newtotal)
  sublen = length(pat) + lastval * 3
  piece = substr(rep1, idx, sublen)
  return replaceFirst(rep1, piece, str3 "," uid_comma)
}

function patchColon(v,   str3, pat, total, newtotal, rep1, idx, lastval, sublen, piece) {
  v = norm(v)
  if (length(v) < 12) return v
  str3 = "33:" hex2(ulen)
  pat = ""
  if (match(v, /33:0[047A]/)) pat = substr(v, RSTART, RLENGTH)
  if (pat == "") {
    total = substr(v, 2, 2)
    newtotal = hex2(parsehex(total) + ulen + 2)
    rep1 = replaceFirst(v, total, newtotal)
    idx = lastIndexChar(rep1, "}")
    if (idx == 0) return rep1
    return substr(rep1, 1, idx - 1) ":" str3 ":" uid_colon substr(rep1, idx)
  }
  idx = index(v, pat)
  lastval = hexval(substr(pat, length(pat), 1))
  total = substr(v, 2, 2)
  newtotal = hex2(parsehex(total) - lastval + ulen)
  rep1 = replaceFirst(v, total, newtotal)
  sublen = length(pat) + lastval * 3
  piece = substr(rep1, idx, sublen)
  return replaceFirst(rep1, piece, str3 ":" uid_colon)
}

function patchAtqa(v,   rawIdx, blockLen, sb, idx, end, search, repl, rest) {
  v = norm(v)
  if (length(v) < 12) return v
  if (match(v, /33,0[047A]/)) rawIdx = index(v, substr(v, RSTART, RLENGTH))
  else rawIdx = -1
  blockLen = (ulen + 2) * 3
  sb = v
  search = "30,01"; repl = "30,01,04"
  idx = index(sb, search)
  if (idx > rawIdx && idx < rawIdx + blockLen) {
    rest = substr(sb, rawIdx + blockLen)
    p = index(rest, search)
    idx = (p > 0 ? rawIdx + blockLen + p - 1 : 0)
  }
  if (idx > 0) {
    end = idx + 8
    if (end <= rawIdx || idx >= rawIdx + blockLen) {
      sb = substr(sb, 1, idx - 1) repl substr(sb, end)
    }
  }
  search = "31,01"; repl = "31,01,00"
  idx = index(sb, search)
  if (idx > rawIdx && idx < rawIdx + blockLen) {
    rest = substr(sb, rawIdx + blockLen)
    p = index(rest, search)
    idx = (p > 0 ? rawIdx + blockLen + p - 1 : 0)
  }
  if (idx > 0) {
    end = idx + 8
    if (end <= rawIdx || idx >= rawIdx + blockLen) {
      sb = substr(sb, 1, idx - 1) repl substr(sb, end)
    }
  }
  return sb
}
