#!/bin/sh
# Mesure la consommation et la veille du SoC entre deux relevés.
# Rien ne tourne pendant la mesure : on relève avant, on relève après.
#
#   ./mesure-veille.sh debut <nom>     juste avant d'éteindre l'écran
#   ./mesure-veille.sh fin             après avoir rallumé l'écran
#   ./mesure-veille.sh diag [fichier]  état des sous-systèmes, à lancer après une veille
#
# À lancer en root (doas ou sudo) pour lire les compteurs debugfs.
# Compatible busybox sh (postmarketOS).
set -eu

STATE="${TMPDIR:-/var/tmp}/mesure-veille.state"
LOG="${MESURE_LOG:-$HOME/mesures-veille.log}"

BAT=""
for t in /sys/class/power_supply/*/type; do
    if [ "$(cat "$t")" = "Battery" ]; then
        BAT=$(dirname "$t")
        break
    fi
done
[ -n "$BAT" ] || { echo "aucune batterie dans /sys/class/power_supply" >&2; exit 1; }

rd() { cat "$1" 2>/dev/null || echo "?"; }

# Champ "Count" d'un compteur qcom_stats (aosd, cxsd), ou "?" s'il est absent.
qcount() {
    f=/sys/kernel/debug/qcom_stats/$1
    [ -r "$f" ] && awk -F: '/Count/ {gsub(/ /, "", $2); print $2; exit}' "$f" || echo "?"
}

snapshot() {
    mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
    echo "t=$(date +%s)"
    echo "boot=$(rd /proc/sys/kernel/random/boot_id)"
    # Horloge monotone: elle s'arrête pendant la veille, contrairement à date.
    echo "mono=$(awk '/^now at/ {print int($3 / 1000000000); exit}' /proc/timer_list 2>/dev/null | grep . || echo "?")"
    echo "charge=$(rd "$BAT/charge_now")"
    echo "capacity=$(rd "$BAT/capacity")"
    echo "status=$(rd "$BAT/status")"
    echo "suspend_ok=$(rd /sys/power/suspend_stats/success)"
    echo "suspend_fail=$(rd /sys/power/suspend_stats/fail)"
    echo "aosd=$(qcount aosd)"
    echo "cxsd=$(qcount cxsd)"
    echo "adsp=$(qcount adsp)"
}

delta() { # delta <avant> <après>, "?" si l'un des deux est inconnu
    case "$1$2" in *\?*) echo "?";; *) echo $(( $2 - $1 ));; esac
}

case "${1:-}" in
debut)
    name="${2:-sans-nom}"
    { echo "name=$name"; snapshot; echo "waydroid=$(waydroid status 2>/dev/null | awk -F'\t+' '/^Container/ {print $2}')"; } > "$STATE"
    cat /proc/interrupts > "$STATE.irq"
    waydroid status 2>/dev/null | sed -n '1,2p' || true
    echo "Relevé de départ pris ($name, batterie: $BAT)."
    echo "Débranchez, éteignez l'écran, attendez au moins 1 h, puis lancez: $0 fin"
    ;;
fin)
    [ -f "$STATE" ] || { echo "pas de relevé de départ: lancez d'abord '$0 debut <nom>'" >&2; exit 1; }
    get() { sed -n "s/^$1=//p" "$2"; }
    END="$STATE.end"
    snapshot > "$END"

    name=$(get name "$STATE")
    dt=$(delta "$(get t "$STATE")" "$(get t "$END")")
    [ "$dt" -ge 1 ] || dt=1
    c0=$(get charge "$STATE"); c1=$(get charge "$END")
    {
        echo "=== $name — $(date '+%Y-%m-%d %H:%M') — durée ${dt} s"
        [ "$(get boot "$STATE")" = "$(get boot "$END")" ] \
            || echo "!!! le téléphone a redémarré pendant la mesure : compteurs remis à zéro, résultats NON VALABLES"
        [ "$(get status "$END")" = "Discharging" ] \
            || echo "!!! chargeur branché avant le relevé de fin : la charge mesurée est faussée"
        case "$c0$c1" in
        *\?*) echo "charge_now indisponible; capacité: $(get capacity "$STATE") % -> $(get capacity "$END") %";;
        *)    echo "charge: $c0 -> $c1 µAh, moyenne $(( (c0 - c1) * 3600 / dt / 1000 )) mA";;
        esac
        awake=$(delta "$(get mono "$STATE")" "$(get mono "$END")")
        case "$awake" in
        \?) echo "temps en veille: inconnu (/proc/timer_list illisible, lancer en root)";;
        *)  slept=$(( dt - awake )); [ "$slept" -ge 0 ] || slept=0  # arrondis à la seconde près
            echo "temps en veille: $slept s sur $dt s ($(( slept * 100 / dt )) %)";;
        esac
        echo "état batterie: $(get status "$STATE") -> $(get status "$END")"
        wd_end=$(waydroid status 2>/dev/null | awk -F'\t+' '/^Container/ {print $2}')
        [ -n "$(get waydroid "$STATE")$wd_end" ] && echo "conteneur Waydroid: $(get waydroid "$STATE") -> $wd_end"
        echo "mises en veille réussies: +$(delta "$(get suspend_ok "$STATE")" "$(get suspend_ok "$END")")" \
             " échouées: +$(delta "$(get suspend_fail "$STATE")" "$(get suspend_fail "$END")")"
        echo "veille profonde SoC: aosd +$(delta "$(get aosd "$STATE")" "$(get aosd "$END")")" \
             " cxsd +$(delta "$(get cxsd "$STATE")" "$(get cxsd "$END")")"
        echo "veille ADSP: +$(delta "$(get adsp "$STATE")" "$(get adsp "$END")")"
        if [ -f "$STATE.irq" ]; then
            echo "interruptions les plus fréquentes pendant la mesure (nombre, par seconde, source):"
            cat /proc/interrupts | awk -v dt="$dt" '
                function total(   i, n) { n = 0; for (i = 2; i <= NF && $i ~ /^[0-9]+$/; i++) n += $i; last = i; return n }
                function label(   i, l) { l = ""; for (i = last; i <= NF; i++) l = l " " $i; return l }
                NR == FNR { if ($1 ~ /:$/) before[$1] = total(); next }
                $1 ~ /:$/ { n = total() - before[$1]; if (n > 0) printf "%d %.1f %s%s\n", n, n / dt, $1, label() }
            ' "$STATE.irq" - | sort -rn | head -10 | sed 's/^/  /'
        fi
        echo "dernière IRQ de réveil: $(rd /sys/power/pm_wakeup_irq)"
        if [ -r /sys/kernel/debug/wakeup_sources ]; then
            echo "sources de réveil les plus actives (nom, active_count, total_time ms):"
            awk 'NR > 1 && $2 > 0 {print $7, $1, $2}' /sys/kernel/debug/wakeup_sources \
                | sort -rn | head -8 | awk '{print "  " $2, $3, $1}'
        fi
    } | tee -a "$LOG"
    rm -f "$STATE" "$END" "$STATE.irq"
    echo "Résultat ajouté à $LOG"
    ;;
diag)
    # Instantané de ce qui peut retenir le SoC éveillé. À lancer en root.
    mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
    OUT="${2:-$HOME/diag-veille.txt}"
    {
        echo "### uname";            uname -a
        echo "### mem_sleep";        rd /sys/power/mem_sleep
        echo "### qcom_stats (un bloc par sous-système: Count = entrées en veille)"
        for f in /sys/kernel/debug/qcom_stats/*; do
            [ -f "$f" ] && { echo "--- $(basename "$f")"; cat "$f"; }
        done
        echo "### cpuidle cpu0 (nom, usage, temps µs)"
        for d in /sys/devices/system/cpu/cpu0/cpuidle/state*; do
            [ -d "$d" ] && echo "$(rd "$d/name") $(rd "$d/usage") $(rd "$d/time")"
        done
        echo "### domaines d'alimentation"
        rd /sys/kernel/debug/pm_genpd/pm_genpd_summary
        echo "### états d'inactivité des domaines CPU (cluster)"
        for d in /sys/kernel/debug/pm_genpd/power-domain-c*; do
            [ -r "$d/idle_states" ] && { echo "--- $(basename "$d")"; cat "$d/idle_states"; }
        done
        echo "### horloges actives (nom, enable_count)"
        awk 'NR > 2 && $2 ~ /^[0-9]+$/ && $2 > 0 {print $1, $2}' /sys/kernel/debug/clk/clk_summary 2>/dev/null
        echo "### cmdline"; rd /proc/cmdline
        echo "### sync_state des contrôleurs d'alimentation (1 = votes de démarrage relâchés)"
        for f in /sys/devices/platform/soc*/*rsc*/*power-controller*/state_synced \
                 /sys/devices/platform/soc*/*clock-controller*/state_synced; do
            [ -r "$f" ] && echo "$f: $(cat "$f")"
        done
        echo "### remoteproc"
        for d in /sys/class/remoteproc/*; do
            [ -d "$d" ] && echo "$(basename "$d") $(rd "$d/name") $(rd "$d/state")"
        done
        echo "### rfkill"
        for d in /sys/class/rfkill/*; do
            [ -d "$d" ] && echo "$(rd "$d/name") soft=$(rd "$d/soft") hard=$(rd "$d/hard")"
        done
        echo "### wakeup_sources"
        rd /sys/kernel/debug/wakeup_sources
        echo "### dmesg PM"
        dmesg 2>/dev/null | grep -iE "PM: |suspend|rpmh|aoss" | tail -60
    } > "$OUT" 2>&1
    echo "Diagnostic écrit dans $OUT"
    ;;
*)
    sed -n '2,9p' "$0"
    exit 1
    ;;
esac
