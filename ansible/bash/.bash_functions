## Toggle prompt set by $PS1 (pseudo terminal prompt 1) between short and long.

PS1_PREFIX="\[\e]0;\u@\h: \w\a\]\[\033[01;32m\]\u@"
PS1_SUFFIX="\[\033[00m\]:\[\033[01;34m\]\w $\[\033[00m\] "
HOSTNAME_DEFAULT="\h"

declare -A hostname_map
hostname_map["$HOSTNAME"]="$HOSTNAME_DEFAULT"
hostname_map["$HOSTNAME_DEFAULT"]="$HOSTNAME"

hostname_map["SandstoneRasPi4b8GbPowerMonitor"]="shed"
hostname_map["shed"]="SandstoneRasPi4b8GbPowerMonitor"

hostname_map["SandstonePi3bPlusSchoolRoom"]="schoolroom"
hostname_map["schoolroom"]="SandstonePi3bPlusSchoolRoom"

hostname_map["SandstoneRasPi3BPlusStageWall"]="stagewall"
hostname_map["stagewall"]="SandstoneRasPi3BPlusStageWall"

HOSTNAME_CURRENT=$HOSTNAME

tps1() {
    if [[ -n "$VIRTUAL_ENV" ]]; then
        echo "Not while the virtualenv is active"
        return
    fi

    HOSTNAME_CURRENT=${hostname_map[$HOSTNAME_CURRENT]}
    PS1="${PS1_PREFIX}${HOSTNAME_CURRENT}${PS1_SUFFIX}"
}


## Update system packages

APT_UPD_CMD="sudo apt update; echo
sudo apt -y dist-upgrade; echo
sudo apt -y autoremove; echo"

upd() {
    MONTH=$(date "+%m")

    if [ $MONTH -eq 12 ]; then
        echo "Code freeze, no system updates in December"
        return
    fi

    echo -e "$APT_UPD_CMD\n"
    eval "$APT_UPD_CMD"
    date >> ~/.upd.log
}


## Update Python packages. Activate the virtual environment before using.

REQUIREMENTS_FILE="/tmp/requirements-upp.txt"

upp() {
    pip install --upgrade pip setuptools || return
    OUTDATED=$(pip list --outdated) || return
    test -z "$OUTDATED" && return
    echo "$OUTDATED"

    pip freeze > $REQUIREMENTS_FILE || return
    sed -i 's/==/>=/g' $REQUIREMENTS_FILE || return
    pip install -r $REQUIREMENTS_FILE --upgrade | grep -v 'Requirement already satisfied'
    rm $REQUIREMENTS_FILE
    echo
    pip list --outdated
}


## Check all Sandstone Dashboard services

declare -A service_map
service_map["SandstoneRasPi4b8GbPowerMonitor"]="getTemps.service getPressures.service getSHT30.service
                                                getWeather.service sensor_config_backup.timer promtail.service
                                                prometheus-node-exporter.service nodered.service mosquitto.service"
service_map["SandstoneRasPi3BPlusStageWall"]="getTemps.service promtail.service prometheus-node-exporter.service"
service_map["SandstonePi3bPlusSchoolRoom"]="getTemps.service promtail.service prometheus-node-exporter.service"

checkservices() {
    local status
    local green="\033[32m"
    local light_red="\033[91m"
    local reset="\033[0m"

    for SERVICE in ${service_map[$HOSTNAME]}; do
        status=$(systemctl is-active "$SERVICE")

        if [[ "$status" == "active" ]]; then
            status="${green}${status}${reset}"
        elif [[ "$status" == "failed" ]]; then
            status="${light_red}${status}${reset}"
        fi

        printf '%-35s%b\n' "$SERVICE" "$status"
    done
}


## View I2C sensor IDs. 0x44 (SHT30), 0x48 (Pressure)

checki2c() {
    local bold=$(tput bold)
    local normal=$(tput sgr0)

    if command -v i2cdetect >/dev/null 2>&1; then
        i2cdetect -y 1
        if [[ -f "$HOME/SandstoneDashboard/recover_i2c.py" && "$1" != "-s" ]]; then
            echo -e "\n${bold}I2C device recovery steps:${normal}"
            echo "cd ~/SandstoneDashboard && python recover_i2c.py --help"
        fi
    else
        echo "i2cdetect command not on this system"
        echo
    fi
}


## Show last temperatures in or follow getTemps.log

gettemps() {
    local logfile="/var/log/SandstoneDashboard/getTemps.log"

    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        echo "Show last temperatures in or follow getTemps.log; display temps with color coding."
        echo "Usage: gettemps [-f]"
        echo "  -f: follow log file"
        return
    fi

    if [[ "$1" == "-f" ]]; then
        tail -f "$logfile"
    else
        tac "$logfile" | awk '
            /Working sensors/ { found=1; next }
            found && /Reading temperatures from device files/ { exit }
            found && /\/sys\/bus\/w1\/devices\/28-.+\/w1_slave/ { print }
        '
    fi | perl -pe '
        s/(-?\d+(?:\.\d+)?)°F/
            ($1 <= 32 ? "\e[38;5;75m" :
             $1 < 34  ? "\e[96m" :
             $1 < 50  ? "\e[32m" : "\e[93m") . $& . "\e[0m"/ge
    '
}


## Show last humidity reading in getSHT30.log

gethumidity() {
    tac /var/log/SandstoneDashboard/getSHT30.log | GREP_COLORS='ms=01' grep -m 1 --color=always Humidity
}


## Show last pressure reading in getPressures.log

getpressure() {
    tac /var/log/SandstoneDashboard/getPressures.log | GREP_COLORS='ms=01' grep -m 1 --color=always PSI
}


## Show latest weather data in getWeather.log

getweather() {
    tac /var/log/SandstoneDashboard/getWeather.log | GREP_COLORS='ms=01' grep -m 1 --color=always -E 'High|Low|Tomorrow High|Tomorrow Low|Wind|Gust'
}


## Read 1-Wire temperature sensors

checktemps() {
    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        echo "Read 1-Wire temperature sensors and display in Fahrenheit with color coding."
        echo "Usage: checktemps [-l] [-n]"
        echo "  -l: Loop every 5 seconds"
        echo "  -n: Suppress title lookup from config file"
        return
    fi

    local dir temp_file device_id title

    while true; do
        date "+%F %T"

        for dir in /sys/bus/w1/devices/28-*; do
            temp_file="$dir/temperature"

            if [[ ! -f "$temp_file" ]]; then
                echo "$dir: ERROR (temperature file missing)"
                continue
            fi

            title=""
            device_id=$(basename "$dir")
            if [[ ! " $* " =~ " -n " ]]; then
                title=$(viewconfig "$device_id" -t 2>/dev/null)
            fi

            printf "%s: " "$temp_file"

            awk -v title="$title" '{
                temp = ($1 / 1000.0) * 1.8 + 32  # Bad or missing data is treated as 0 and converted to 32°F

                if (temp <= 32)
                    color = "\033[38;5;75m"  # Cornflower blue
                else if (temp < 34)
                    color = "\033[96m"  # Cyan
                else if (temp < 50)
                    color = "\033[32m"  # Green
                else
                    color = "\033[93m"  # Yellow

                printf "%6s %s%5.1f°F\033[0m %s\n", $1, color, temp, title
            }' "$temp_file"
        done

        [[ ! " $* " =~ " -l " ]] && break
        sleep 5
    done
}


# View configuration for 1-Wire temperature sensors

viewconfig() {
    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        echo "View configuration for 1-Wire temperature sensors from the Sandstone Dashboard config file."
        echo "Usage: viewconfig <device_id match> [-t]"
        echo "  -t: Show only the title of the sensor"
        return
    fi

    local config="$HOME/SandstoneDashboard/config/getTemps.json"

    if [[ ! -f "$config" ]]; then
        echo "Config file not found: $config" >&2
        return 1
    fi

    if [[ -z "$1" ]]; then
        jq --arg host "$HOSTNAME" '.[$host]' "$config"
        return
    fi

    local pattern="$1"

    if [[ "$2" == "-t" ]]; then
        jq --arg host "$HOSTNAME" --arg pattern "$pattern" \
           -r '.[$host] | .[] | select(.id | contains($pattern)) | .title' \
           "$config"
    else
        jq --arg host "$HOSTNAME" --arg pattern "$pattern" \
           -r '.[$host] | with_entries(select(.value.id | contains($pattern)))' \
           "$config"
    fi
}


## View TCP connections for ports 445|3100|8086|9100 

checkports() {
    sudo netstat -antp |
        grep -E '^Proto|:445[[:space:]]|:3100[[:space:]]|:8003[[:space:]]|:8086[[:space:]]|:1883[[:space:]]|:9100[[:space:]]' |
        awk '
        BEGIN {
            reset     = "\033[0m"
            yellow    = "\033[33m"
            magenta   = "\033[35m"
            cyan      = "\033[36m"
            light_red = "\033[91m"
            orange    = "\033[38;5;208m"
        }
        /^Proto/ { print; next }
        {
            line = $0
            gsub(/:445([[:space:]]|$)/, cyan "&" reset, line)
            gsub(/:3100([[:space:]]|$)/, yellow "&" reset, line)
            gsub(/:8003([[:space:]]|$)/, light_red "&" reset, line)
            gsub(/:8086([[:space:]]|$)/, magenta "&" reset, line)
            gsub(/:1883([[:space:]]|$)/, light_red "&" reset, line)
            gsub(/:9100([[:space:]]|$)/, orange "&" reset, line)
            print line
        }'
}


## Test InfluxDB connection

testinflux() {
    local env_file="$HOME/SandstoneDashboard/.env"
    local curl_opts=(-fsS)
    local magenta="\033[95m"
    local reset="\033[0m"
    local resource="ping"

    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        echo "Test to connection InfluxDB in: $env_file"
        echo "Usage: testinflux [-v]"
        echo "  -v: Verbose output"
        return 0
    fi

    if [[ "$1" == "-v" ]]; then
        curl_opts=(-fv)
    fi

    source "$env_file" || return 1

    if curl "${curl_opts[@]}" "http://$INFLUXDB_HOST:$INFLUXDB_PORT/$resource"; then
        printf "Connection to ${magenta}$INFLUXDB_HOST:$INFLUXDB_PORT/$resource${reset} succeeded\n"
    else
        printf "Connection to ${magenta}$INFLUXDB_HOST:$INFLUXDB_PORT/$resource${reset} failed\n"
        return 1
    fi
}


## Test Loki connection

testloki() {
    local loki_config="/etc/promtail/config.yml"
    local curl_opts=(-fsSI)
    local yellow="\033[33m"
    local reset="\033[0m"
    local loki_url loki_address
    local resource="metrics"

    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        echo "Test connection to Loki in: $loki_config"
        echo "Usage: testloki [-v]"
        echo "  -v: Verbose output"
        return 0
    fi

    if [[ "$1" == "-v" ]]; then
        curl_opts=(-fvI)
    fi

    if [[ ! -f "$loki_config" ]]; then
        echo "Loki config file not found: $loki_config" >&2
        return 1
    fi

    loki_url=$(grep -A1 clients: "$loki_config" | grep url:)
    loki_address=$(echo "$loki_url" | grep -v '^[[:space:]]*#' | awk -F/ '{print $3}')

    if [[ -z "$loki_address" ]]; then
        echo "Loki address not found in config file: $loki_config" >&2
        return 1
    fi

    if curl "${curl_opts[@]}" "http://$loki_address/$resource" >/dev/null; then
        printf "Connection to ${yellow}$loki_address/$resource${reset} succeeded\n"
    else
        printf "Connection to ${yellow}$loki_address/$resource${reset} failed\n"
        return 1
    fi
}


## Test SMB connection

testsmb() {
    local env_file="$HOME/SandstoneDashboard/.env"
    local cyan="\033[96m"
    local reset="\033[0m"
    local nc_result

    if [[ "$1" == "-h" || "$1" == "--help" ]]; then
        echo "Test connection to SMB server in $env_file"
        echo "Usage: testsmb"
        return 0
    fi

    source "$env_file" || return 1
    nc_result=$(nc -zv "$SMB_SERVER_IP" "$SMB_SERVER_PORT" 2>&1)

    if [[ $? -eq 0 ]]; then
        echo "$nc_result" | awk -v cyan="$cyan" -v reset="$reset" '{
            for (i=1; i<=NF; i++) {
                if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) { $i = cyan $i reset }
                if ($(i+1) == "port" && $i ~ /^[0-9]+$/) { $i = cyan $i reset }
            }
            print
        }'
    else
        echo "$nc_result" | awk -v cyan="$cyan" -v reset="$reset" '{
            for (i=1; i<=NF; i++) {
                if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) { $i = cyan $i reset }
                if ($i == "port" && $(i+1) ~ /^[0-9]+$/) { $(i+1) = cyan $(i+1) reset }
            }
            print
        }'
    fi
}


## Show latest YoLink sensor data in yolink-sensors.log

getyolink() {
    tail /var/log/yolink-sensors.log | jq -r '
        .payload |
        if .device_name == "YoLink Valve" then
            "\(.reported_at) \(.device_name) \(.state)"
        else
            "\(.reported_at) \(.device_name) " +
            (if .temperature_f <= 32 then "\u001b[38;5;75m"
             elif .temperature_f < 34 then "\u001b[96m"
             elif .temperature_f < 50 then "\u001b[32m"
             else "\u001b[93m" end) +
            "\(.temperature_f)\u001b[0m"
        end
    '
}


## All Sandstone Dashboard checks

checkall() {
    local checkall_cmds=(checkservices checkports "checki2c -s" gethumidity getpressure gettemps getweather getyolink)

    for CMD in "${checkall_cmds[@]}"; do
        eval "$CMD"; echo
    done
}


## Sandstone Dashboard commands and logs

ssdcommands() {
    local -a BAT_CMD=(cat)

    if command -v batcat >/dev/null 2>&1; then
        BAT_CMD=(batcat -pp -l bash)
    elif command -v bat >/dev/null 2>&1; then
        BAT_CMD=(bat -pp -l bash)
    fi

    test -f ~/.ascii_nomic.txt && { echo; cat ~/.ascii_nomic.txt; }

    "${BAT_CMD[@]}" <<'EOF'
  --- Sandstone Dashboard Quick Checks ---
checkservices         # Check all Sandstone Dashboard services
checktemps            # Read 1-Wire temp senser files, show IDs: -l to loop
viewconfig            # View temp sensor config: <ID match>, -t for title only
checki2c              # View I2C sensor IDs. 0x44 (SHT30), 0x48 (Pressure)

gettemps              # Show last temp readings in getTemps.log: -f to follow
getpressure           # Show last pressure reading in getpressures.log
gethumidity           # Show last humidity reading in getSHT30.log
getweather            # Show latest weather data in getWeather.log
getyolink             # Show latest YoLink sensor data in yolink-sensors.log

checkports            # View TCP connections, ports 445|3100|8086|9100|8003|1883
testinflux            # Test connection to InfluxDB: -v for verbose
testloki              # Test connection to Loki: -v for verbose
testsmb               # Test connection to SMB server

  --- Application Logs ---
tail -f /var/log/SandstoneDashboard/getTemps.log       # Follow getTemps.log
tail -f /var/log/SandstoneDashboard/getPressures.log   # Follow getPressures.log
tail -f /var/log/SandstoneDashboard/getSHT30.log       # Follow getSHT30.log
tail -f /var/log/SandstoneDashboard/getWeather.log     # Follow getWeather.log

  --- Service Logs (Journal) ---
journalctl -fu getTemps.service                # Follow journal for getTemps
journalctl -fu getPressures.service            # Follow journal for getPressures
journalctl -fu getSHT30.service                # Follow journal for getSHT30
journalctl -fu getWeather.service              # Follow journal for getWeather
node-red-log                                   # Follow journal for Node-RED
journalctl -fu mosquitto.service               # Follow journal for Mosquitto

  --- Systemd Services ---
systemctl status getTemps.service              # Status of getTemps.service
systemctl status getPressures.service          # Status of getPressures.service
systemctl status getSHT30.service              # Status of getSHT30.service
systemctl status getWeather.service            # Status of getWeather.service
systemctl status nodered.service               # Status of nodered.service
systemctl status mosquitto.service             # Status of mosquitto.service

  --- System Monitoring ---
systemctl --failed                       # List any failed services
df -hT                                   # Show disk usage
free -h                                  # Show memory usage
uptime                                   # Show system uptime, load averages
top                                      # Show processes, also try htop or btop
ps -fu pi                                # Show processes for the pi user

EOF
}
