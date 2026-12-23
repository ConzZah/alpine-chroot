#!/usr/bin/env sh

### /// alpine-chroot.sh // ConzZah // 2026-12-23 08:42 ///

## exit if we're running on termux
[ -n "$TERMUX__PREFIX" ] && printf '%s\n' "--> SORRY, THIS CAN'T RUN ON TERMUX." && exit 1

## set important vars
cr="$HOME/.alpine-chroots" ## <-- $cr is where your chroots live
cb="$HOME/alpine-chroot-backups" ## <-- $cb is where your backups are stored
ca="$HOME/.cache" ## <-- $ca is where the minirootfs archives are stored
basic_packages="nano bash" ## <-- packages that will be installed on creation of new chroot

## make sure $cr, $cb and $ca exist
mkdir -p "${cr}" "${cb}" "${ca}"
cd "${cr}" || exit 1

## find out if we're a 0 or 1000 (root or normal user)
[ "$(id -u)" = "1000" ] && {
## next, check if sudo is present,
## else use doas, if we're on alpine
command -v sudo >/dev/null && doso="sudo"
[ -f "/etc/alpine-release" ] && doso="doas"
}

## check the current $arch, and exit if it doesn't match.
arch="$(uname -m)"
case "$arch" in
x86_64) : ;;
aarch64) : ;;
armhf) : ;;
armv7*) arch="armv7" ;;
loongarch64) : ;;
ppc64le) : ;;
riscv64) : ;;
s390x) : ;;
i686|i586|i486) arch="x86" ;;
*) printf '\n%s\n' "--> SORRY, ARCHITECTURE: ${arch} IS NOT SUPPORTED." && exit 1
esac

## edit $PATH, so chroot can be found
PATH="${PATH}:/sbin:/usr/sbin"

## check for missing deps
deps="mountpoint mount chroot curl grep uniq find tar sed cut rev fzf"
missing_deps=""
## if any $dep is missing, write it to $missing deps
for dep in $deps; do
! command -v "$dep" >/dev/null && missing_deps="$missing_deps $dep"
done

## if $missing deps is nonzero, tell the user which are missing & exit 1
[ -n "$missing_deps" ] && printf '\n%s\n%s\n' "--> ERROR: THE FOLLOWING DEPS ARE MISSING:" "$missing_deps" && exit 1


init () {
## count $existing_chroots
## if there are none, create one.
count_chroots "${cr}"
[ "$existing_chroot_count" = "0" ] && { create_chroot; exit ;}

## if $chroot_on_launch is nonzero, go ahead and try to boot into the chroot that was requested.
[ -n "$chroot_on_launch" ] && { launch_chroot "$chroot_on_launch"; exit ;}

## if there is one or more, launch fzf and ask the user
[ "$existing_chroot_count" -ge "1" ] && {

chroot_name="$(printf '%s\n' "$existing_chroots"| sed "s#$cr/##"| fzf --header='--> CHOOSE CHROOT ^')"
[ -z "$chroot_name" ] && exit 1
cd "${cr}/${chroot_name}" && \
launch_chroot && exit 0
}

## if $chroot_name is still empty we can't proceed.
[ -z "$chroot_name" ] && exit 1
[ -n "$chroot_name" ] && mkdir -p "${cr}/${chroot_name}" && cd "${cr}/${chroot_name}" || exit 1
}


create_chroot () {
[ -z "$1" ] && {
printf '%s' "--> GIVE YOUR CHROOT A NAME: "
read -r chroot_name
[ -z "${chroot_name}" ] && exit 1
}

## check the length of the name
chroot_name_length="$(printf '%s' "$chroot_name"| wc -c)"
[ "$chroot_name_length" = "0" ] && \
printf '\n%s\n\n' "--> ERROR: THE CHROOT NAME CANNOT BE EMPTY." && exit 1

## if $chroot_name checks out, check if the dir already exists
[ -d "${cr}/${chroot_name}" ] && printf '\n%s\n\n' "--> ERROR: ${cr}/${chroot_name} ALREADY EXISTS." && exit 1
mkdir -p "${cr}/${chroot_name}" && \
cd "${cr}/${chroot_name}" || exit 1 
dl_minirootfs
launch_chroot
}


dl_minirootfs () {
## download the most recent minirootfs for $arch
printf '\n%s\n\n' "--> DOWNLOADING MINIROOTFS.." && {
minirootfs=""
minirootfs="$(curl -s 'https://alpinelinux.org/downloads/'| grep -o "href.*alpine-minirootfs-.*$arch.*.tar.gz"| cut -d '"' -f 2-| sort| uniq | sed 's~&#x2F;~/~g')"
alp="$(printf '%s\n' "$minirootfs"| rev| cut -d '/' -f 1| rev)" ## <-- actual filename

## download & extract $alp if it doesn't exist
[ ! -f "${ca}/${alp}" ] && {
curl -#Lo "${ca}/${alp}" "$minirootfs" || exit 1
}
printf '\n%s\n' "--> EXTRACTING: ${alp}"
tar -xvf "${ca}/${alp}" -C "${cr}/${chroot_name}" || exit 1
copy_resolv_conf

## install the basics
## (NOTE: if /bin/sh is used as login shell, stuff won't be sourced correctly)
printf '\n%s\n\n' "--> INSTALLING BASIC PACKAGES: '$(printf  '%s' "${basic_packages}"| sed 's# #, #g')'.."
$doso chroot "${cr}/${chroot_name}" '/bin/sh' -c "apk add $basic_packages"

## write .bashrc so we end up in /root instead of in / when chrooting
printf '%s\n' "cd /root" > "${cr}/${chroot_name}/root/.bashrc"
}
}

## make sure we have internet lol
copy_resolv_conf () { cp -f "/etc/resolv.conf" "${cr}/${chroot_name}/etc/resolv.conf" ;}


mount_stuff () {
printf '\n%s\n' "--> ENTERING CHROOT: ${cr}/$chroot_name"
$doso mount -o bind "/proc" "${cr}/${chroot_name}/proc" && printf '%s\n' "--> MOUNTED: ${cr}/${chroot_name}/proc" && \
$doso mount -o bind "/dev" "${cr}/${chroot_name}/dev" && printf '%s\n' "--> MOUNTED: ${cr}/${chroot_name}/dev" && \
$doso mount -o bind "/dev/pts" "${cr}/${chroot_name}/dev/pts" && printf '%s\n\n' "--> MOUNTED: ${cr}/${chroot_name}/dev/pts" && \
$doso mount -o bind "/sys" "${cr}/${chroot_name}/sys" && printf '%s\n\n' "--> MOUNTED: ${cr}/${chroot_name}/sys" || exit 1
}


unmount_stuff () {
mountpoint -q "${cr}/${chroot_name}/proc" && $doso umount "${cr}/${chroot_name}/proc" && printf '%s\n' "--> UNMOUNTED: ${cr}/${chroot_name}/proc"
mountpoint -q "${cr}/${chroot_name}/dev/pts" && $doso umount "${cr}/${chroot_name}/dev/pts" && printf '%s\n' "--> UNMOUNTED: ${cr}/${chroot_name}/dev/pts"
mountpoint -q "${cr}/${chroot_name}/dev" && $doso umount "${cr}/${chroot_name}/dev" && printf '%s\n' "--> UNMOUNTED: ${cr}/${chroot_name}/dev"
mountpoint -q "${cr}/${chroot_name}/sys" && $doso umount "${cr}/${chroot_name}/sys" && printf '%s\n' "--> UNMOUNTED: ${cr}/${chroot_name}/sys"
}


launch_chroot () {
unmount_stuff
copy_resolv_conf
mount_stuff
$doso chroot "${cr}/${chroot_name}" '/bin/bash' -i || exit 1
}


delete_minirootfs () {
count_chroots "${cr}"

## if $1 is nonzero, assign it to $chroot name
process_input "$1"

## if $chroot_name is still empty, open fzf
[ -z "$chroot_name" ] && {

## if $existing_chroot_count is 0, exit.
[ "$existing_chroot_count" = "0" ] && printf '\n%s\n\n' "--> ERROR: THERE ARE NO CHROOTS TO DELETE!" && exit 1
chroot_name="$(printf '%s\n' "$existing_chroots"| sed "s#$cr/##"| fzf --header='--> CHOOSE CHROOT TO DELETE ^')"
[ -z "$chroot_name" ] && exit 1
}

printf '\n\n%s' "--> DO YOU REALLY WANT TO DELETE: '$chroot_name'? [y/N] "
read -r yn
case $yn in
'y'|'Y') :;;
*) printf '\n%s\n\n' "--> DELETE CANCELED" && exit 0 
esac

unmount_stuff
[ ! -d "${cr}/${chroot_name}/root" ] && printf '\n%s\n\n' "--> ERROR: '${chroot_name}' DOESN'T EXIST, NOTHING TO DELETE." && exit 1
[ -d "${cr}/${chroot_name}/root" ] && printf '\n%s\n\n' "--> PURGING: '${chroot_name}'.." && $doso rm -rf "${cr}/${chroot_name}" && exit 0 || exit 1
}


## ISSA TRAP ##
trap unmount_stuff INT EXIT


backup_minirootfs () {
cd "${cr}" || exit 1
count_chroots "${cr}"

## if $1 is nonzero, assign it to $chroot name
process_input "$1"

## if $chroot_name is still empty, open fzf
[ -z "$chroot_name" ] && {

## if $existing_chroot_count is 0, exit.
[ "$existing_chroot_count" = "0" ] && printf '\n%s\n\n' "--> ERROR: THERE ARE NO CHROOTS TO BACK UP!" && exit 1
chroot_name="$(printf '%s\n' "$existing_chroots"| sed "s#$cr/##"| fzf --header='--> CHOOSE CHROOT TO BACK UP ^')"
[ -z "$chroot_name" ] && exit 1
}

## check if the chroot actually exists.
[ ! -d "${cr}/${chroot_name}/root" ] && \
printf '%s\n' "--> ERROR: '${cr}/${chroot_name}' DOES NOT EXIST." && exit 1

## if the chroot exists, check if there is already a backup and prompt the user to overwrite it if thats the case
[ -f "${cb}/${chroot_name}~$(date +"%Y-%m-%d-%H%M").tar.gz" ] && {
printf '\n%s\n\n%s' "--> WARNING: ${cb}/${chroot_name}~$(date +"%Y-%m-%d-%H%M").tar.gz EXISTS ALREADY" "--> DO YOU WANT TO OVERWRITE IT? [y/N]"
read -r yn
case $yn in
'y'|'Y') :;;
*) printf '\n%s\n\n' "--> OVERWRITE CANCELED" && exit 0
esac
}

[ -d "${cr}/${chroot_name}/root" ] && \
printf '\n%s\n' "--> BACKING UP: '${cr}/${chroot_name}'.."
$doso tar -czvf "${cb}/${chroot_name}~$(date +"%Y-%m-%d-%H%M").tar.gz" "${chroot_name}"

}


restore_minirootfs () {
count_chroots "${cb}"

## if $1 is nonzero, assign it to $chroot name
process_input "$1"

## if $chroot_name is still empty, open fzf
[ -z "$chroot_name" ] && {

## if $existing_chroot_count is 0, exit.
[ "$existing_chroot_count" = "0" ] && printf '\n%s\n\n' "--> ERROR: THERE ARE NO CHROOTS TO RESTORE!" && exit 1
chroot_name="$(printf '%s\n' "$existing_chroots"| sed "s#$cb/##"| fzf --header='--> CHOOSE CHROOT TO RESTORE ^')"
[ -z "$chroot_name" ] && exit 1
}

## check if the chroot backup actually exists.
[ ! -f "${cb}/${chroot_name}" ] && \
printf '%s\n' "--> ERROR: '${cb}/${chroot_name}' DOES NOT EXIST." && exit 1

## if the backup does exist, create $chroot_basename
[ -f "${cb}/${chroot_name}" ] && {
chroot_basename="$(printf '%s' "$chroot_name"| cut -d '~' -f 1)"

## if the dir: ${cr}/${chroot_basename} exists already, ask the user if they want to overwrite it
[ -d "${cr}/${chroot_basename}" ] && {
printf '\n%s\n\n%s' "--> WARNING: ${cr}/${chroot_basename} EXISTS ALREADY" "--> DO YOU WANT TO OVERWRITE IT? [y/N]"
read -r yn
case $yn in
'y'|'Y') :;;
*) printf '\n%s\n\n' "--> OVERWRITE CANCELED" && exit 0
esac
}

## create the dir and start the restore
mkdir -p "${cr}/${chroot_basename}"
$doso tar -xvf "${cb}/${chroot_name}" -C "${cr}"

## write $chroot_basename to $chroot_name so launch_chroot has the right value
chroot_name="${chroot_basename}"
}
}


count_chroots () {
existing_chroots=""

## if $1 is nonzero assign it to $dir
## NOTE: $dir is either $cr or $cb
[ -n "$1" ] && dir="$1"
existing_chroots="$(find "$dir" -maxdepth 1 |sed -e '1 d' -e '/^$/d')"
existing_chroot_count="$(printf '%s\n' "$existing_chroots"| sed '/^$/d'| wc -l)"
}


process_input () {
[ -n "$1" ] && {
chroot_name="$1"

## edit $chroot_name, so it actually only contains the name
chroot_name="$(printf '%s' "$chroot_name"| rev| cut -d '/' -f 1| rev)"
}
return 0
}

chroot_on_launch=""
while [ "$#" -gt "0" ]; do
case $1 in

## creates alpine rootfs
'-c'|'-C'|'--create') shift
[ -n "$1" ] && chroot_name="$1"; create_chroot "$1"; exit
;;

## deletes alpine rootfs
'-d'|'-D'|'--delete') shift
[ -n "$1" ] && chroot_name="$1"; delete_minirootfs "$1"; exit
;;

## backs up alpine rootfs
'-b'|'-B'|'--backup') shift
[ -n "$1" ] && chroot_name="$1"; backup_minirootfs "$1"; exit
;;

## restores alpine rootfs
'-r'|'-R'|'--restore') shift
[ -n "$1" ] && chroot_name="$1"; restore_minirootfs "$1"; launch_chroot; exit
;;

## shows help page
'-h'|'-H'|'--help')
printf '%s\n\n' "
  alpine-chroot.sh // ConzZah // 2026
 -c / --create       CREATE NEW CHROOT
 -d / --delete       DELETE CHROOT
 -b / --backup       BACKUP CHROOT
 -r / --restore      RESTORE CHROOT
 -h / --help         SHOW THIS HELP PAGE"
exit ;;

## if any argument is unknown, check if there is a chroot that matches.
## NOTE: this can only be done once, every other attempt will be ignored.
*) [ -z "${chroot_on_launch}" ] && {
[ -d  "${cr}/${1}" ]  || [ -d "${1}" ]  && {

## check if the path/name actually is a valid chroot.
if [ -f "${cr}/${1}/etc/os-release" ] || [ -f "${1}/etc/os-release" ]; then valid_chroot="1"
else printf '\n%s\n\n' "--> ERROR: DIRECTORY EXISTS, BUT IT IS NOT A VALID CHROOT." && exit 1; fi

## should $chroot_on_launch not have been set yet, AND $valid_chroot is nonzero, assign user input to $chroot_on_launch.
[ -n "$valid_chroot" ] && chroot_on_launch="${1}" || exit 1
chroot_on_launch="$(printf '%s' "${chroot_on_launch}"| sed "s#${cr}/##g")"
chroot_name="${chroot_on_launch}"
}
}
shift
;;
esac
done
### LAUNCH ###
init "$chroot_on_launch"
