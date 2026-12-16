# Sourced by the two package scripts. Only the runtime framework's relative
# links can appear in the bundle. Reject unexpected links before copying.
check_bundle_links() {
    local app=$1 framework link count=0 target
    framework="$app/Contents/Frameworks/Sparkle.framework"
    [[ -d "$app" && ! -L "$app" ]] || return 1
    while IFS= read -r -d '' link; do
        case "$link" in
            "$framework/Versions/Current") target=B ;;
            "$framework/Sparkle"|"$framework/Resources"|"$framework/Updater.app"|"$framework/Autoupdate")
                target="Versions/Current/${link##*/}" ;;
            *) return 1 ;;
        esac
        [[ "$(readlink "$link")" == "$target" && -e "$link" ]] || return 1
        count=$((count + 1))
    done < <(find "$app" -type l -print0)
    if [[ -d "$framework" ]]; then
        [[ $count == 5 ]]
    else
        [[ $count == 0 ]]
    fi
}
