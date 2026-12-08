#!/usr/bin/env bash
set -o errexit
set -o nounset
set -o pipefail

url='https://xff.cz/megatools/builds'
expected='
megatools-1.10.2.tar.gz
megatools-1.10.3.tar.gz
megatools-1.11.0.20220519.tar.gz
megatools-1.11.1.20230212.tar.gz
megatools-1.11.1.20241028.tar.gz
megatools-1.11.3.20250203.tar.gz
megatools-1.11.3.20250401.tar.gz
megatools-1.11.4.20250411.tar.gz
megatools-1.11.5.20250706.tar.gz
megatools-1.12.2.20261116.tar.gz
megatools-1.12.3.20261204.tar.gz
'
expnames='megatools-[a-zA-Z0-9._-]*\.tar\.gz'
exptitle='Index of /builds/'

torhost='127.0.0.1'
torport='9950'
torctrl='9951'
torprox="socks5://${torhost}:${torport}"
torpass=''

ncflags=''
if [[ "$(nc -h 2>&1 | head -n1 || true)" == *'OpenBSD'* ]]; then
	ncflags='-N'
fi

torcmd() {
	printf 'AUTHENTICATE "%s"\r\n%s\r\n' "${torpass}" "$1" |\
		nc ${ncflags} "${torhost}" "${torctrl}" 2>/dev/null
}

torprogress() {
	local progress='0'
	local bootstrap="$(torcmd 'GETINFO status/bootstrap-phase')"
	if [[ "${bootstrap}" == *'PROGRESS='* ]]; then
		local part="${bootstrap#*PROGRESS=}"
		progress="${part%% *}"
	fi
	printf '%s' "${progress}"
}

torwait() {
	local prev=''
	local curr='0'
	while true; do
		curr="$(torprogress)"
		if [[ "${curr}" != "${prev}" ]]; then
			echo "Tor progress: ${curr}%"
			prev="${curr}"
		fi
		if [[ "${curr}" == '100' ]]; then
			break
		fi
		sleep 0.1
	done
}

tornew() {
	torcmd 'SIGNAL NEWNYM'
	torwait
}

torcurl() {
	curl --proxy "${torprox}" "$@"
}

cleanup() {
	if [[ "${torpass}" != '' ]]; then
		echo 'Tor shutdown...'
		torcmd 'SIGNAL SHUTDOWN'
		torpass=''
	fi
}

trap cleanup EXIT INT TERM

response=''
for i in {1..50}; do
	echo "Attempt: ${i}"
	if [[ "${i}" == 2 ]]; then
		torpass="$(uuidgen)"
		tor \
			--RunAsDaemon 1 \
			--SocksPort "${torport}" \
			--ControlPort "${torctrl}" \
			--HashedControlPassword "$(tor --hash-password "${torpass}")"
		torwait
	fi

	curlcmd='curl'
	if [[ "${i}" != 1 ]]; then
		if [[ "${i}" != 2 ]]; then
			tornew
		fi
		curlcmd='torcurl'
	fi

	response="$("${curlcmd}" -v --max-time 10 -k -f -L -s "${url}" || true)"
	if [[ "${response}" == *"${exptitle}"* ]]; then
		break
	fi
done
echo "RESPONSE:"
echo '----------------------------------------'
echo "${response}"
echo '----------------------------------------'

code=0
while read -r f; do
	if [[ "${expected}" != *$'\n'"${f}"$'\n'* ]]; then
		echo "UNKNOWN: ${f}"
		code=1
	fi
done < <(grep -o "${expnames}" <<< "${response}" | sort -u)

exit "${code}"
