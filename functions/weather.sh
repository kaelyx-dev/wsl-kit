weather () {
    local default_location
    default_location="$(wsl_kit_get_conf weather.location)"
    default_location="${default_location:-Newcastle}"

    wsl_echo "Fetching weather for ${1:-$default_location}"

    if [ "$1" = "-f" ]; then
        curl -s "https://v2d.wttr.in/${2:-$default_location}?m" | head -n -2
        return
    fi

    local location="${1:-$default_location}"
    curl -s "https://wttr.in/${location}?m&format=4"
}