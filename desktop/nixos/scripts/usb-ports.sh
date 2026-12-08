#!/usr/bin/env bash
# Which USB controller and which port is everything on? Read-only; run it on the desktop.
#
#   usb-ports.sh            every USB controller: PCI address, IOMMU group, root ports,
#                           what shares its group, and the devices plugged into it
#   usb-ports.sh plan       check the intended split: HOST_CTRL stays with the host (only the
#                           mouse dongle on it, a free port for a keyboard), VM_CTRLS go to
#                           the VM; says what to unplug and where to move it
#   usb-ports.sh map [id]   move one device (default the Corsair receiver) port to port over
#                           the back panel; prints which controller each port is on
#   usb-ports.sh wizard     plug the Windows devices in one at a time; it reports the
#                           controller + port each lands on and whether they all fit on
#                           one controller that is safe to pass to the VM
#
# plan settings (override in the environment):
#   HOST_CTRL=0000:71:00.4   HOST_KEEP=046d:c539   VM_CTRLS="0000:0b:00.0"
#
# Why: a whole controller can go to the VM (README, "Windows VM"), so everything the VM
# needs (Index, mouse cable, controller, keyboard) must sit on ONE controller, alone in its
# IOMMU group, with nothing the host needs on it.
set -u

HOST_CTRL=${HOST_CTRL:-0000:71:00.4}
HOST_KEEP=${HOST_KEEP:-046d:c539} # the LIGHTSPEED receiver (c091 is the G903 itself, on its cable)
VM_CTRLS=${VM_CTRLS:-"0000:0b:00.0"}

usb=/sys/bus/usb/devices
pci=/sys/bus/pci/devices

# PCI address of the controller behind a USB bus (usbN) or a device (N-P.Q).
ctrl_of() {
  local p
  p=$(readlink -f "$usb/$1") || return 1
  grep -oE '[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f]' <<<"$p" | tail -1
}
group_of() { basename "$(readlink -f "$pci/$1/iommu_group" 2>/dev/null)" 2>/dev/null; }
rd() { cat "$1" 2>/dev/null || true; }
ctrl_name() { lspci -s "${1#0000:}" 2>/dev/null | cut -d: -f3- | sed 's/^ //'; }

# One line per real device (not interface): "name vid:pid class product"
devices() {
  local d n
  for d in "$usb"/*; do
    n=${d##*/}
    [[ $n =~ ^[0-9]+-[0-9.]+$ ]] || continue
    printf '%s %s:%s %s %s\n' "$n" "$(rd "$d/idVendor")" "$(rd "$d/idProduct")" \
      "$(rd "$d/bDeviceClass")" "$(rd "$d/product")"
  done
}

describe() { # name -> "usb5 port 2 (via hub 5-2.1)"
  local n=$1 bus path root
  bus=${n%%-*}
  path=${n#*-}
  root=${path%%.*}
  if [[ $path == *.* ]]; then
    printf 'bus usb%s, root port %s, behind a hub (%s)' "$bus" "$root" "$n"
  else
    printf 'bus usb%s, root port %s' "$bus" "$root"
  fi
}

list() {
  local c g b first
  declare -A seen=()
  for b in "$usb"/usb*; do
    c=$(ctrl_of "${b##*/}") || continue
    [[ -n $c ]] || continue
    [[ ${seen[$c]:-} ]] && continue
    seen[$c]=1
    g=$(group_of "$c")
    echo "=== $c  IOMMU group ${g:-?}  $(ctrl_name "$c")"
    # Root ports per bus: an xHCI has a USB 2 bus and a USB 3 bus; a physical connector
    # is the same port number on both.
    for b in "$usb"/usb*; do
      [[ $(ctrl_of "${b##*/}") == "$c" ]] || continue
      echo "    ${b##*/}: $(rd "$b/maxchild") root ports, $(rd "$b/speed") Mb/s"
    done
    first=1
    local mates
    mates=$(ls "$pci" | while read -r o; do
      [[ $o != "$c" && $(group_of "$o") == "$g" && $(rd "$pci/$o/class") != 0x0604* ]] && echo "$o $(ctrl_name "$o")"
    done)
    if [[ -n $mates ]]; then
      echo "    ! shares IOMMU group with (all must go to the VM together):"
      sed 's/^/        /' <<<"$mates"
    else
      echo "    alone in its IOMMU group (bridges aside): can be passed"
    fi
    while read -r n id cls prod; do
      [[ -n $n && $(ctrl_of "$n") == "$c" ]] || continue
      [[ $first ]] && { echo "    devices (they leave the host if this controller is passed):"; first=; }
      printf '        %-8s %s  %s%s\n' "$n" "$id" "$prod" "$([[ $cls == 09 ]] && echo '  [hub]')"
    done < <(devices)
    [[ $first ]] && echo "    no devices plugged in"
  done
}

plan() {
  local c g n id cls prod used free ok=1 mates o
  echo "Host keeps: $HOST_CTRL (only the receiver $HOST_KEEP, plus a free port for a keyboard)"
  echo "VM gets:    $VM_CTRLS"
  echo

  for c in $VM_CTRLS; do
    g=$(group_of "$c")
    mates=$(for o in $(ls "$pci"); do
      [[ $o != "$c" && $(group_of "$o") == "$g" && $(rd "$pci/$o/class") != 0x0604* ]] && echo "$o"
    done)
    if [[ -n $mates ]]; then
      echo "! $c shares IOMMU group $g with: $mates (they would go too)"; ok=0
    else
      echo "ok $c (group $g) can be passed; everything on it goes to the VM:"
    fi
    devices | while read -r n id cls prod; do
      [[ $(ctrl_of "$n") == "$c" ]] || continue
      if [[ $id == "$HOST_KEEP" ]]; then
        echo "    ! $n $id $prod  <- the host's receiver is here: move it to $HOST_CTRL"
      else
        echo "      $n $id $prod"
      fi
    done
  done

  echo
  g=$(group_of "$HOST_CTRL")
  echo "Host controller $HOST_CTRL (group $g):"
  used=$(devices | while read -r n id _; do
    [[ $(ctrl_of "$n") == "$HOST_CTRL" ]] && { p=${n#*-}; echo "${p%%.*}"; }
  done | sort -u | wc -l)
  free=0
  for b in "$usb"/usb*; do
    [[ $(ctrl_of "${b##*/}") == "$HOST_CTRL" ]] || continue
    local m; m=$(rd "$b/maxchild"); ((m > free)) && free=$m
  done
  devices | while read -r n id cls prod; do
    [[ $(ctrl_of "$n") == "$HOST_CTRL" ]] || continue
    if [[ $id == "$HOST_KEEP" ]]; then echo "    ok $n $id $prod"
    else echo "    ! $n $id $prod  <- move it to a port on a VM controller"
    fi
  done
  echo "    about $((free - used)) of $free root ports free (keyboard port: needs at least 1 besides the receiver)"

  echo
  if ((ok)); then
    echo "Next: fix the ! lines, re-run '$0 plan', then add the VM controllers as PCI host devices."
  else
    echo "Fix the ! lines first."
  fi
}

# Move ONE probe device (default: the Corsair Slipstream receiver) from port to port; records which
# controller each physical rear port belongs to. Port names follow the X870 Steel Legend
# WiFi back panel, as seen from behind the case's rear (left to right, top to bottom).
map_ports() {
  local probe=${1:-1b1c:0a3e} pos n id c found
  local positions=("left column, 1st (top)" "left column, 2nd" "left column, 3rd" "left column, 4th (bottom)"
    "Ultra USB Power, top" "Ultra USB Power, bottom" "orange (Lightning Gaming), top" "orange, bottom"
    "blue (right, under the LAN port)")
  echo "Probe device: $probe. Plug it into each port named, press Enter; s = skip."
  echo
  printf '%-36s %-14s %-6s %s\n' "PORT" "CONTROLLER" "GROUP" "BUS-PORT"
  for pos in "${positions[@]}"; do
    read -rp "Plug $probe into: $pos  [Enter/s] " ans
    [[ $ans == s ]] && continue
    sleep 2
    found=
    while read -r n id _; do
      [[ $id == "$probe" ]] || continue
      c=$(ctrl_of "$n")
      printf '%-36s %-14s %-6s %s\n' "$pos" "$c" "$(group_of "$c")" "$n"
      found=1
    done < <(devices)
    [[ $found ]] || printf '%-36s not seen\n' "$pos"
  done
  echo
  echo "Ports on the same controller can all go to the same place (host or VM)."
}

wizard() {
  local labels=("Valve Index (its one USB cable)" "mouse receiver (stays on the host)" "game controller / dongle" "keyboard for the VM" "spare keyboard for the host")
  declare -A where=() cnt=()
  local before after l n c line
  for l in "${labels[@]}"; do
    before=$(devices | awk '{print $1" "$2}' | sort)
    read -rp "Plug in: $l, in the port you want to use, then press Enter (s = skip): " ans
    [[ $ans == s ]] && continue
    sleep 3 # let it enumerate (the Index takes a moment)
    after=$(devices | awk '{print $1" "$2}' | sort)
    local new
    new=$(comm -13 <(echo "$before") <(echo "$after"))
    if [[ -z $new ]]; then
      echo "  nothing new appeared; try a different port, or it needs power/pairing first"
      continue
    fi
    while read -r n id; do
      [[ -n $n ]] || continue
      c=$(ctrl_of "$n")
      echo "  $id on controller $c (group $(group_of "$c")), $(describe "$n")"
      where[$l]+="$c "
    done <<<"$new"
  done

  echo
  echo "=== Summary"
  declare -A uniq=()
  for l in "${!where[@]}"; do
    for c in ${where[$l]}; do uniq[$c]=1; done
    echo "  $l -> $(tr ' ' '\n' <<<"${where[$l]}" | sort -u | tr '\n' ' ')"
  done
  if ((${#uniq[@]} == 0)); then echo "  nothing was plugged in"; return; fi
  if ((${#uniq[@]} > 1)); then
    echo "  ! They are on ${#uniq[@]} controllers (${!uniq[*]}). Move them onto one."
    return
  fi
  c=${!uniq[*]}
  echo "  All on $c (group $(group_of "$c")): $(ctrl_name "$c")"
  echo "  Other things on that controller, which would leave the host:"
  devices | while read -r n id cls prod; do
    [[ $(ctrl_of "$n") == "$c" ]] && echo "    $n $id $prod"
  done
  echo "  Add $c as a PCI host device in virt-manager; run '$0' to re-check the group."
}

case "${1:-list}" in
  list) list ;;
  plan) plan ;;
  wizard) wizard ;;
  map) shift; map_ports "$@" ;;
  *) echo "usage: $0 [list|plan|wizard|map [vid:pid]]" >&2; exit 2 ;;
esac
