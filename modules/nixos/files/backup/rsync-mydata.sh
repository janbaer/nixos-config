function rsync_remote() {
  local server_address=$1
  local target_dir="${user}@${server_address}:/backup/${2}/"
  local user=$3
  local source_dir="$4"
  local exclude_from_file=$5

  echo "*******************************"
  echo "server_address: $server_address"
  echo "target_dir: $target_dir"
  echo "user: $user"
  echo "source_dir: $source_dir"
  echo "exclude_from_file: $exclude_from_file"
  echo "*******************************"

  echo "backup directory $source_dir to $target_dir"
  echo "------------------------------------------"

  rsync -avu --progress --delete                                  \
        --exclude-from="$exclude_from_file"                       \
        -e "ssh -i /home/$(whoami)/.ssh/id_ed25519-jabasoft-ug"   \
        "${source_dir}" "${target_dir}" || [ $? -eq 24 ]
}

function rsync_local() {
  local mount_dir="/run/media/jan/BACKUP-HD"
  local target_dir="${mount_dir}/${1}/"
  local source_dir="$2"
  local exclude_from_file=$3

  echo "*******************************"
  echo "target_dir: $target_dir"
  echo "source_dir: $source_dir"
  echo "exclude_from_file: $exclude_from_file"
  echo "*******************************"

  (
    if ! mountpoint -q "$mount_dir"; then
      echo "$mount_dir is not mounted, skipping local backup of $source_dir"
      exit 0
    fi

    cd "$mount_dir" || exit 1
    if ! mountpoint -q .; then
      echo "$mount_dir was unmounted during the check, aborting local backup of $source_dir"
      exit 1
    fi

    mkdir -p "${1}"

    echo "backup directory $source_dir to $target_dir"
    echo "------------------------------------------"

    rsync -avu --progress --delete            \
          --exclude-from="$exclude_from_file" \
          "${source_dir}" "${1}/" || [ $? -eq 24 ]
  )
}

function backup {
  local server_address=$1
  local hostname=$2
  local user=$3
  local source_dir=$4
  local exclude_from_file=$5

  echo "Create backup on target-device ${server_address} for computer $hostname for user $user at $(date +%d-%m-%yT%H:%M:%S)"

  local hostname_upper=$(echo $hostname | tr '[a-zA-Z]' '[A-Za-z]')
  local target_dir="$hostname_upper/$user"

  if [ "${server_address}" == "USB" ]; then
    rsync_local "$target_dir" "$source_dir" "$exclude_from_file"
  else
    rsync_remote "$server_address" "$target_dir" "$user" "$source_dir" "$exclude_from_file"
  fi
}

backup "$@"
