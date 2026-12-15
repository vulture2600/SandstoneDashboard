## Common Shell Commands

if command -v lsd >/dev/null; then
    alias als='alias ls=lsd'
    alias lt='lsd --tree'
    alias ltd='lsd --tree -d'
    alias lt1='lsd --tree --depth 1'
    alias lt2='lsd --tree --depth 2'
    alias lt3='lsd --tree --depth 3'
fi

alias ll='ls -l'
alias la='ls -A'
alias lla='ls -lA'
alias lrt='ls -lrt'
alias lart='ls -lArt'
alias lrS='ls -lrS'
alias larS='ls -lArS'

command -v batcat >/dev/null && alias bat=$(which batcat)

## Networking

alias inet='{ ip addr || ifconfig; } 2> /dev/null | grep -w inet'

alias nntp='sudo netstat -ntp | grep -v ^tcp6'
alias nntpa='sudo netstat -ntpa | grep -v ^tcp6'

## Misc

alias tpls='tps1; als'  # Toggle prompt PS1 and set alias ls=lsd
alias activate='source .venv/bin/activate'  # Activate Python virtual environment
alias cdylm='cd ~/.node-red/projects/YoLink-Monitoring'  # Change directory to YoLink-Monitoring Node-RED project
alias checkmodel='cat /proc/device-tree/model; echo'  # Show Raspberry Pi model

alias getpressure='tac /var/log/SandstoneDashboard/getPressures.log | \grep -m 1 PSI'
alias gethumidity='tac /var/log/SandstoneDashboard/getSHT30.log | \grep -m 1 Humidity'

## Object Storage

alias avs3='source ~/sensor_config_s3_sync/venv_s3/bin/activate'
alias s3lv='aws s3api list-object-versions --bucket sandstonedashboard-config'

## View I2C sensor IDs. 0x44 (SHT30), 0x48 (Pressure)

if command -v i2cdetect >/dev/null 2>&1; then
    if [[ -f "$HOME/SandstoneDashboard/recover_i2c.py" ]]; then
        alias checki2c='i2cdetect -y 1; echo -e "\nI2C device recovery steps:\ncd ~/SandstoneDashboard && python recover_i2c.py --help"'
    else
        alias checki2c='i2cdetect -y 1'
    fi
else
    alias checki2c='echo "i2cdetect command not on this system"'
fi

## All Sandstone Dashboard checks
alias checkall='checkservices; echo; checkports; echo; checki2c; echo; checktemps'
