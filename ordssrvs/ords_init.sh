#!/bin/bash
## Copyright (c) 2006, 2026, Oracle and/or its affiliates.
##
## The Universal Permissive License (UPL), Version 1.0
##
## Subject to the condition set forth below, permission is hereby granted to any
## person obtaining a copy of this software, associated documentation and/or data
## (collectively the "Software"), free of charge and under any and all copyright
## rights in the Software, and any and all patent rights owned or freely
## licensable by each licensor hereunder covering either (i) the unmodified
## Software as contributed to or provided by such licensor, or (ii) the Larger
## Works (as defined below), to deal in both
##
## (a) the Software, and
## (b) any piece of software and/or hardware listed in the lrgrwrks.txt file if
## one is included with the Software (each a "Larger Work" to which the Software
## is contributed by such licensors),
##
## without restriction, including without limitation the rights to copy, create
## derivative works of, display, perform, and distribute the Software and make,
## use, sell, offer for sale, import, export, have made, and have sold the
## Software and the Larger Work(s), and to sublicense the foregoing rights on
## either these or other terms.
##
## This license is subject to the following condition:
## The above copyright notice and either this complete permission notice or at
## a minimum a reference to the UPL must be included in all copies or
## substantial portions of the Software.
##
## THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
## IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
## FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
## AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
## LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
## OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
## SOFTWARE.


dump_stack(){
_log_date=$(date "+%y:%m:%d %H:%M:%S")
    local frame=0
    local line_no
    local function_name
    local file_name
    echo -e "BACKTRACE [${_log_date}]\n"
    echo -e "filename:line\tfunction "
    echo -e "-------------   --------"
    while caller $frame ;do ((frame++)) ;done | \
    while read -r line_no function_name file_name;\
    do echo -e "$file_name:$line_no\t$function_name" ;done >&2
}

sep(){
	echo "### ====================================================================================="
}

sub(){
  echo "### $(date +'%Y-%m-%d %H:%M:%S') ### $1"
}

#------------------------------------------------------------------------------
function apex_parameters(){

	sub "APEX parameters"
	echo "external_apex          : ${external_apex:?}"

	APEX_INSTALL=/opt/oracle/apex
	# backward compatibility for ORDS images prior to 24.1.x (included)
	# APEX_HOME is used only here and it is set on images <= 24.1.x
	if [[ -n ${APEX_HOME} ]]; then
		APEX_INSTALL=${APEX_HOME}/${APEX_VER}
		echo "WARNING: APEX_HOME detected, APEX_HOME:${APEX_HOME}; ORDS image may be older than 24.2"
	fi	
	APEX_IMAGES=${APEX_INSTALL}/images
    APEX_VERSION_TXT=${APEX_IMAGES}/apex_version.txt 

    echo "APEX_INSTALL           : $APEX_INSTALL"
    echo "APEX_IMAGES            : $APEX_IMAGES"

}

function setup_instance_api_user(){
  sub "Instance API User"

  if [[ -z "${instance_api_admin_password}" ]]; then
    echo "ERROR: instance_api_admin_password not set; cannot create Instance API admin user"
    return 1
  fi
  
  echo "Configuring ORDS instance API admin user: ${instance_api_admin_user}"
  local IAPIUSR="${instance_api_admin_user}"
  local IAPIPWD="${instance_api_admin_password}"
  
  printf '%s\n%s\n' "${IAPIPWD}" "${IAPIPWD}" | ords --config "${ORDS_CONFIG}" config user add "${IAPIUSR}" "System Administrator" 
  echo "User list"
  ords --config "${ORDS_CONFIG}" config user list		

}

function global_parameters(){

	# not used, unset to avoid warning message
    unset JAVA_TOOL_OPTIONS
	if [[ -n "${JDK_JAVA_OPTIONS}" ]]
	then
		echo "JDK_JAVA_OPTIONS: ${JDK_JAVA_OPTIONS}"
	fi

	sub "Creating config/global subfolders"
	echo "ORDS_CONFIG: ${ORDS_CONFIG}"
	mkdir -pv "${ORDS_CONFIG}/global/doc_root"

	sub "Cloning setup from staging to global"
	cp -rLv "${ORDS_CONFIG}/stage/"* "${ORDS_CONFIG}/global/"

	# check for password encryption
	if [[ -n "${ENC_PRV_KEY}" ]]; then
		ENC_PRV_KEY_PATH="/opt/oracle/sa/encryptionPrivateKey"
		ENC_PRV_KEY_FILE="${ENC_PRV_KEY_PATH}/${ENC_PRV_KEY}"
		echo "encryption key name    : ${ENC_PRV_KEY}"
		[[ -f "${ENC_PRV_KEY_FILE}" ]] || echo "ERROR: encryption key not found"
		javac /opt/oracle/sa/scripts/RSADecryptOAEP.java -d /opt/oracle/ords/scripts/
	fi	
}

#------------------------------------------------------------------------------
prepare_pool_connect_string() {
	local -n _x_conn_string="${1}"
	local -r _conn_type="${2}"
	local -r _user="${3%%/ *}"
	local -r _pwd="${4}"

	sub "Connect string"
    if [[ -n "${_user}" ]]
	then
	  echo "username       : ${_user}"
    else
	  echo "username       : / (SEPS)" 
	fi 

	if [[ $_conn_type == "customurl" ]]; then
		local -r _conn=$($ords_cfg_cmd get db.customURL | tail -1)
	elif [[ $_conn_type == "tns" ]]; then
		local -r _tns_service=$($ords_cfg_cmd get db.tnsAliasName | tail -1)
		local -r _conn=${_tns_service}
	elif [[ $_conn_type == "basic" ]]; then
		local -r _host=$($ords_cfg_cmd get db.hostname | tail -1)
		local -r _port=$($ords_cfg_cmd get db.port | tail -1)
		local -r _service=$($ords_cfg_cmd get db.servicename | tail -1)
		local -r _sid=$($ords_cfg_cmd get db.sid | tail -1)

		if [[ -n ${_host} ]] && [[ -n ${_port} ]]; then
			if [[ -n ${_service} ]] || [[ -n ${_sid} ]]; then
				local -r _conn=${_host}:${_port}/${_service:-$_sid}
			fi
		fi
	elif [[ $_conn_type == "zipWallet" ]]; then 
		local -r _zip_wallet_service=$($ords_cfg_cmd get db.wallet.zip.service | tail -1)
		local -r _conn="${_zip_wallet_service}"
	else
	   echo "Empty or unknown connectionType, ignoring"
	   return 0
	fi

    if [[ ( -n ${_conn} ) ]]; then
      echo "connect string : ${_conn}"
	  _x_conn_string="${_user}/${_pwd}@${_conn}"
	  if [[ ${_user} == "SYS" ]]; then
	    _x_conn_string="${_x_conn_string=} AS SYSDBA"
	  fi
	fi
}

#------------------------------------------------------------------------------
function check_wallet_unzip_needed(){

	config[unzipped_wallet_path]=""
	config[wallet_zip_has_tns]=false
	config[unzip_needed]=false
	# Read paths through the existing ORDS configuration command.
	local _tns_admin _wallet_zip_path _status

	config[tns_admin]=""
	_tns_admin=$($ords_cfg_cmd get db.tnsDirectory 2>&1)
	_status=$?
	_tns_admin="${_tns_admin##*$'\n'}"
	if [[ ${_tns_admin} == *"Cannot get setting"* ]]; then
		_tns_admin=""
	elif (( _status != 0 )) || [[ ${_tns_admin} != /* ]]; then
		echo "ERROR: Unable to read db.tnsDirectory: ${_tns_admin}"
		return 1
	fi
	config[tns_admin]="${_tns_admin}"

	config[wallet_zip_path]=""
	_wallet_zip_path=$($ords_cfg_cmd get db.wallet.zip.path 2>&1)
	_status=$?
	_wallet_zip_path="${_wallet_zip_path##*$'\n'}"
	if [[ ${_wallet_zip_path} == *"Cannot get setting"* ]]; then
		_wallet_zip_path=""
	elif (( _status != 0 )) || [[ ${_wallet_zip_path} != /* ]]; then
		echo "ERROR: Unable to read db.wallet.zip.path: ${_wallet_zip_path}"
		return 1
	fi
	config[wallet_zip_path]="${_wallet_zip_path}"

	if [[ -z ${config[wallet_zip_path]} ]]; then
		return 0
	fi

	sub "Wallet preparation check"
	echo "ZIP wallet path        : ${config[wallet_zip_path]}"
	if [[ -n ${config[tns_admin]} ]]; then
		echo "External TNS directory : ${config[tns_admin]}"
		echo "External tnsnames.ora   : ${_tns_admin%/}/tnsnames.ora"
	fi
	local _wallet_entries
	_wallet_entries=$(jar tf "${_wallet_zip_path}")
	local _rc=$?
	if (( _rc > 0 )); then
		echo "ERROR: Unable to inspect wallet ${_wallet_zip_path}"
		return "${_rc}"
	fi
	echo "ZIP wallet entries:"
	printf '%s\n' "${_wallet_entries}"
	if grep -Fxq 'tnsnames.ora' <<< "${_wallet_entries}"; then
		config[wallet_zip_has_tns]=true
		echo "ZIP contains tnsnames.ora: yes"
	elif grep -q '/tnsnames\.ora$' <<< "${_wallet_entries}"; then
		echo "ERROR: Bundled tnsnames.ora must be at the root of the ZIP wallet"
		return 1
	else
		echo "ZIP contains tnsnames.ora: no"
		if [[ -z ${config[tns_admin]} || ! -f "${_tns_admin}/tnsnames.ora" ]]; then
			echo "ERROR: ZIP wallet has no tnsnames.ora and no external TNS file is available"
			return 1
		fi
		# SQLcl needs the wallet assembled with the external TNS files.
		config[unzip_needed]=true
	fi

	return 0
}

function prepare_unzipped_wallet(){

	config[unzipped_wallet_path]=""
	local -r _tns_admin="${config[tns_admin]}"
	local -r _wallet_zip_path="${config[wallet_zip_path]}"
	local -i _rc=0

	sub "Preparing unzipped wallet"
	echo "WARNING: Unzipped wallet is for init SQLcl and ORDS installation only; ORDS runtime uses original files."
	local -r _unzipped_wallet_dir="${ORDS_CONFIG}/databases/${pool_name}/unzipped_wallet"
	echo "Extracting ZIP wallet into ${_unzipped_wallet_dir}"
	mkdir -p "${_unzipped_wallet_dir}" || return 1
	rm -rf "${_unzipped_wallet_dir}/"* || return 1
	pushd "${_unzipped_wallet_dir}" > /dev/null || return 1
	jar xf "${_wallet_zip_path}"
	_rc=$?
	popd > /dev/null || return 1
	if (( _rc > 0 )); then
		echo "ERROR: Unable to extract wallet ${_wallet_zip_path}"
		return "${_rc}"
	fi
	if [[ ${config[wallet_zip_has_tns]} != "true" ]]; then
		cp -L "${_tns_admin}/tnsnames.ora" "${_unzipped_wallet_dir}/" || return 1
	fi
	chmod -R go-rwx "${_unzipped_wallet_dir}/"* || return 1
	config[unzipped_wallet_path]="${_unzipped_wallet_dir}"

	return 0
}

function setup_sql_environment(){

	sub "Configuring SQLcl environment"

	# These settings belong to this pool's SQLcl processes, not ORDS itself.
	config[cloudconfig]=""
	config[cloudconfig_command]=""
	config[sqlcl_tns_admin]="${config[tns_admin]}"
	config[sqlcl_wallet_location]=""
	if [[ -n ${config[unzipped_wallet_path]} && ${config[wallet_zip_has_tns]} != "true" ]]; then
		config[sqlcl_tns_admin]="${config[unzipped_wallet_path]}"
		config[sqlcl_wallet_location]="${config[unzipped_wallet_path]}"
	elif [[ -n ${config[wallet_zip_path]} ]]; then
		# Complete ZIP wallets retain SQLcl's bundled cloud configuration handling.
		config[cloudconfig]="${config[wallet_zip_path]}"
		config[cloudconfig_command]="set cloudconfig ${config[wallet_zip_path]}"
	fi
	echo "SQLcl TNS_ADMIN       : ${config[sqlcl_tns_admin]}"
	echo "SQLcl wallet location : ${config[sqlcl_wallet_location]}"
	echo "SQLcl cloudconfig     : ${config[cloudconfig]}"

	# Applied by both SQL runners without changing the parent environment.
	sqlcl_env=(-u TNS_ADMIN)
	[[ -n ${config[sqlcl_tns_admin]} ]] && sqlcl_env+=("TNS_ADMIN=${config[sqlcl_tns_admin]}")
	if [[ -n ${config[sqlcl_wallet_location]} ]]; then
		sqlcl_env+=("JAVA_TOOL_OPTIONS=${JAVA_TOOL_OPTIONS:+${JAVA_TOOL_OPTIONS} }-Doracle.net.wallet_location=${config[sqlcl_wallet_location]}")
	fi

	return 0
}

function run_sql {
	local -r _sql="${1}"
	local -n _output="${2}"
	local -r _heading="${3-off}"
	local -i _rc=0
	
	if [[ -z ${_sql} ]]; then
		dump_stack
		echo "FATAL: missing SQL calling run\_sql" && exit 1
	fi

	# NOTE to maintainer; the heredoc must be TAB indented
	_output=$(env "${sqlcl_env[@]}" sql -S -nohistory -noupdates /nolog <<-EOSQL
		WHENEVER SQLERROR EXIT 1
		WHENEVER OSERROR EXIT 1
		${config[cloudconfig_command]}
		connect ${config[connect]}
		set serveroutput on size 10000 echo off pause off feedback off
		set heading ${_heading} wrap off linesize 1000 pagesize 0
		SET TERMOUT OFF VERIFY OFF DEFINE OFF
		${_sql}
		exit;
		EOSQL
	)
	_rc=$?

	if (( _rc > 0 )); then
		dump_stack
		echo "SQLERROR: ${_output}"
	fi
	
	return $_rc
}

#------------------------------------------------------------------------------
function run_sql_stream {
	local -r _sql="${1}"
	local -i _rc=0

	if [[ -z ${_sql} ]]; then
		dump_stack
		echo "FATAL: missing SQL calling run_sql_stream" && exit 1
	fi

	# NOTE to maintainer; the heredoc must be TAB indented
	env "${sqlcl_env[@]}" sql -S -nohistory -noupdates /nolog <<-EOSQL
		WHENEVER SQLERROR EXIT 1
		WHENEVER OSERROR EXIT 1
		${config[cloudconfig_command]}
		connect ${config[connect]}
		set serveroutput on size 10000 echo off pause off feedback off
		set heading off wrap off linesize 1000 pagesize 0
	    SET TERMOUT ON VERIFY OFF DEFINE OFF
		${_sql}
		exit;
		EOSQL
	_rc=$?

	if (( _rc > 0 )); then
		dump_stack
		echo "SQLERROR: streamed SQL failed"
	fi

	return $_rc
}

#------------------------------------------------------------------------------
function check_adb() {
	local -n _is_adb=$1

	sub "ADB check"

	local -r _adb_chk_sql="
		DECLARE
			invalid_column exception;
			pragma exception_init (invalid_column,-00904);
			adb_check integer;
		BEGIN
			EXECUTE IMMEDIATE q'[SELECT COUNT(*) FROM (
			SELECT JSON_VALUE(cloud_identity, '\$.DATABASE_OCID') AS database_ocid 
			  FROM v\$pdbs) t
			 WHERE t.database_ocid like '%AUTONOMOUS%']' INTO adb_check;
			DBMS_OUTPUT.PUT_LINE(adb_check);
		EXCEPTION WHEN invalid_column THEN
			DBMS_OUTPUT.PUT_LINE('0');
		END;
		/"
	echo "Checking if Database is an ADB"
	run_sql "${_adb_chk_sql}" "_adb_check"
	_rc=$?

	if (( _rc == 0 )); then
		_adb_check=${_adb_check//[[:space:]]/}
		if (( _adb_check == 1 )); then
			_is_adb=${_adb_check//[[:space:]]/}
			echo "ADB : yes"
		else
			echo "ADB : no"
		fi
	else
		echo "ADB check failed"
	fi

	return ${_rc}
}

# Escape a shell value so it can be safely embedded as a PL/SQL string literal.
# Example: abc'def -> 'abc''def'
function plsql_literal() {
	local _value="${1}"

	if [[ "${_value}" == *$'\n'* || "${_value}" == *$'\r'* ]]; then
		echo "FATAL: value must not contain newline characters" >&2
		return 1
	fi

	_value="${_value//\'/\'\'}"
	printf "'%s'" "${_value}"
}

function create_adb_user() {
	local -r _pool_name="${1}"
                        
	local _config_user
	_config_user=$($ords_cfg_cmd get db.username | tail -1)

	if [[ -z "${_config_user}" ]] || [[ "${_config_user}" == "ORDS_PUBLIC_USER" ]]; then
		echo "FATAL: You must specify a db.username <> ORDS_PUBLIC_USER in pool \"${_pool_name}\""
		dump_stack
		return 1
	fi

	if [[ "${config[dbpassword]}" == *"'"* || "${config[dbpassword]}" == *'"'* ]]; then
		echo "FATAL: dbpassword contains unsupported characters" >&2
		return 1
	fi
	
	local _config_user_lit
	local _dbpassword_lit
	_config_user_lit=$(plsql_literal "${_config_user}") || return 1
	_dbpassword_lit=$(plsql_literal "${config[dbpassword]}") || return 1

	local -r _adb_user_sql="
    DECLARE
      l_user        VARCHAR2(255);
      l_cdn         VARCHAR2(255);
      l_config_user VARCHAR2(255)  := ${_config_user_lit};
      l_dbpassword  VARCHAR2(4000) := ${_dbpassword_lit};

      FUNCTION quote_user(p_value VARCHAR2) RETURN VARCHAR2 IS
      BEGIN
        RETURN DBMS_ASSERT.ENQUOTE_NAME(p_value, FALSE);
      END;

      FUNCTION quote_password(p_value VARCHAR2) RETURN VARCHAR2 IS
	  BEGIN
        RETURN '\"' || p_value || '\"';
      END;

    BEGIN
      BEGIN
        SELECT USERNAME INTO l_user FROM DBA_USERS WHERE USERNAME = l_config_user;

        EXECUTE IMMEDIATE 'ALTER USER ' || quote_user(l_config_user) || ' PROFILE ORA_APP_PROFILE';

        EXECUTE IMMEDIATE 'ALTER USER ' || quote_user(l_config_user) ||
                          ' IDENTIFIED BY ' || quote_password(l_dbpassword);

		DBMS_OUTPUT.PUT_LINE(l_config_user || ' Exists - Password reset');
      EXCEPTION
        WHEN NO_DATA_FOUND THEN
          EXECUTE IMMEDIATE 'CREATE USER ' || quote_user(l_config_user) ||
                            ' IDENTIFIED BY ' || quote_password(l_dbpassword) ||
                            ' PROFILE ORA_APP_PROFILE';

		  DBMS_OUTPUT.PUT_LINE(l_config_user || ' Created');
      END;

      EXECUTE IMMEDIATE 'GRANT CONNECT TO ' || quote_user(l_config_user);

      BEGIN
        SELECT USERNAME INTO l_user FROM DBA_USERS WHERE USERNAME='ORDS_PLSQL_GATEWAY_OPER';
          EXECUTE IMMEDIATE 'ALTER USER \"ORDS_PLSQL_GATEWAY_OPER\" PROFILE DEFAULT';
          EXECUTE IMMEDIATE 'ALTER USER \"ORDS_PLSQL_GATEWAY_OPER\" NO AUTHENTICATION';
		  DBMS_OUTPUT.PUT_LINE('ORDS_PLSQL_GATEWAY_OPER Exists');
        EXCEPTION
          WHEN NO_DATA_FOUND THEN
            EXECUTE IMMEDIATE 'CREATE USER \"ORDS_PLSQL_GATEWAY_OPER\" NO AUTHENTICATION PROFILE DEFAULT';
			DBMS_OUTPUT.PUT_LINE('ORDS_PLSQL_GATEWAY_OPER Created');
      END;

      EXECUTE IMMEDIATE 'GRANT CONNECT TO \"ORDS_PLSQL_GATEWAY_OPER\"';

      EXECUTE IMMEDIATE 'ALTER USER \"ORDS_PLSQL_GATEWAY_OPER\" GRANT CONNECT THROUGH ' ||
                        quote_user(l_config_user);

      ORDS_ADMIN.PROVISION_RUNTIME_ROLE (
          p_user => l_config_user
        ,p_proxy_enabled_schemas => TRUE
      );

      ORDS_ADMIN.CONFIG_PLSQL_GATEWAY (
          p_runtime_user => l_config_user
        ,p_plsql_gateway_user => 'ORDS_PLSQL_GATEWAY_OPER'
      );

	  -- TODO: Only do this if ADB APEX Version <> this ORDS Version
      BEGIN
        SELECT images_version INTO L_CDN
          FROM APEX_PATCHES
        where is_bundle_patch = 'Yes'
        order by patch_version desc
        fetch first 1 rows only;
      EXCEPTION WHEN NO_DATA_FOUND THEN
        select version_no INTO L_CDN
          from APEX_RELEASE;
      END;

      apex_instance_admin.set_parameter(
          p_parameter => 'IMAGE_PREFIX',
          p_value     => 'https://static.oracle.com/cdn/apex/'||L_CDN||'/'
      );
    END;
	/"

	local _adb_user_sql_output
	run_sql "${_adb_user_sql}" "_adb_user_sql_output"
	_rc=$?

	echo "Installation Output: ${_adb_user_sql_output}"
	return ${_rc}
}

#------------------------------------------------------------------------------
function apex_compare_versions() {
	local _db_ver=$1
	local _im_ver=$2

	echo "database APEX version : $_db_ver"
	echo "install  APEX version : $_im_ver"

	IFS='.' read -r -a _db_ver_array <<< "$_db_ver"
	IFS='.' read -r -a _im_ver_array <<< "$_im_ver"

	# Compare each component
	local i
	for i in "${!_db_ver_array[@]}"; do
		if [[ "${_db_ver_array[$i]}" -lt "${_im_ver_array[$i]}" ]]; then
		# _db_ver < _im_ver (upgrade)
			return 0
		elif [[ "${_db_ver_array[$i]}" -gt "${_im_ver_array[$i]}" ]]; then
		# _db_ver < _im_ver (do nothing)
			return 1
		fi
	done
	# _db_ver == __im_ver (do nothing)
	return 1
}

#------------------------------------------------------------------------------
ords_client_version(){
	sub "ORDS client version" 
	ORDSVERSION=$(ords --config "${ORDS_CONFIG}" --version 2>&1 | tail -1)
	echo "ords_client_version : \"$ORDSVERSION\""
}

#------------------------------------------------------------------------------
set_ords_secret() {
	local -r _pool_name="${1}"
	local -r _config_key="${2}"
	local -r _config_val="${3}"
	local -i _rc=0

	if [[ -n "${_config_val}" ]]; then
		echo "Setting ${_config_key} in pool \"${_pool_name}\""
		ords --config "$ORDS_CONFIG" config --db-pool "${_pool_name}" secret --password-stdin "${_config_key}" 2>&1 <<< "${_config_val}"|tail -1
		_rc=$?
	else
		echo "${_config_key} in pool \"${_pool_name}\" is not defined"
		_rc=0
	fi

	return ${_rc}
}

#------------------------------------------------------------------------------
setup_credentials(){
		

		sub "Setup Credentials"

		# reading users from env
		for key in dbusername dbadminuser dbcdbadminuser dbconnectiontype; do
                var_key="${pool_prefix}_${key}"
				var_val="${!var_key}"
				if [[ (-n "${var_val}") ]]; then  
                  config[${key}]="${var_val}"
				fi
        done

		# reading passwords from env and eventually decrypting
        for key in dbpassword dbadminuserpassword dbcdbadminuserpassword; do
                var_key="${pool_prefix}_${key}"
                echo "Obtaining value from initContainer variable: ${var_key}"
                var_val="${!var_key}"
				if [[ (-n "${var_val}") && (-n "${ENC_PRV_KEY}") && (-f "${ENC_PRV_KEY_FILE}") ]]; then 
				  echo "Decrypting ${var_key}"
				  cd /opt/oracle/ords/scripts || return
				  var_val_enc=${var_val}
				  var_val=$(java RSADecryptOAEP "${ENC_PRV_KEY}" "${var_val_enc}")  
				fi

				if [[ (-n "${var_val}") ]]; then  
                  config[${key}]="${var_val}"
				fi
        done

        # Set ORDS Secrets
		echo "Saving ORDS credentials"
		local -i rc=0
        set_ords_secret "${pool_name}" "db.password" "${config[dbpassword]}"
        rc=$((rc + $?))
        set_ords_secret "${pool_name}" "db.adminUser.password" "${config[dbadminuserpassword]}"
        rc=$((rc + $?))
        set_ords_secret "${pool_name}" "db.cdb.adminUser.password" "${config[dbcdbadminuserpassword]}"
        rc=$((rc + $?))

        if (( rc > 0 )); then
            echo "FATAL: Unable to set configuration for pool \"${pool_name}\""
			return 1
		fi

	return 0
}

#------------------------------------------------------------------------------
ords_upgrade() {
        local -r _pool_name="${1}"
        local -i _rc=0

	sub "ORDS install/upgrade"

        if [[ -n "${config[dbadminuser]}" ]]; then

                local -a _connection_args=()
                if [[ ${config[dbconnectiontype]} == "zipWallet" ]]; then
                        local _tns_alias
                        _tns_alias=$($ords_cfg_cmd get db.wallet.zip.service) || {
                                echo "ERROR: Unable to read db.wallet.zip.service for pool ${_pool_name}"
                                return 1
                        }
                        _tns_alias="${_tns_alias##*$'\n'}"
                        if [[ -z ${_tns_alias} || ${_tns_alias} == *"Cannot get setting"* ]]; then
                                echo "ERROR: Missing db.wallet.zip.service for pool ${_pool_name}"
                                return 1
                        fi
                        if [[ -z ${config[unzipped_wallet_path]} ]]; then
                                prepare_unzipped_wallet || return 1
                        fi
                        _connection_args=(--db-tns-dir "${config[unzipped_wallet_path]}" --db-tns-alias "${_tns_alias}")
                fi

                local -a _pool_name_args=()
                if [[ ${_pool_name} != "default" ]]; then
                        _pool_name_args=(--db-pool "${_pool_name}")
                fi

                echo "Performing ORDS install/upgrade as ${config[dbadminuser]} into ${config[dbusername]} on pool ${_pool_name}"
                ords --config "$ORDS_CONFIG" install "${_pool_name_args[@]}" --db-only \
                        --admin-user "${config[dbadminuser]}" "${_connection_args[@]}" \
                        --password-stdin <<< "${config[dbadminuserpassword]}"
                _rc=$?

                # Dar be bugs below deck with --db-user so using the above
                # ords --config "$ORDS_CONFIG" install --db-pool "$1" --db-only \
                #       --admin-user "$ords_admin" --db-user "$ords_user" --password-stdin <<< "${!2}"
		else
			echo "WARNING: Admin user not set, skipping ORDS install/upgare"
        fi

        return $_rc
}



#------------------------------------------------------------------------------
function get_apex_version() {
	local -n _db_apex_version="${1}"
	local -n _db_apex_status="${2}"
	local -n _db_apex_schema="${3}"
	local -i _rc=0

	sub "APEX version check"

	local -r _ver_sql="
		SELECT NVL(VERSION, '-') || '|' || NVL(STATUS, '-') || '|' || NVL(SCHEMA, '-')
		  FROM DBA_REGISTRY
		 WHERE COMP_ID='APEX';"
	local _apex_registry=""
	run_sql "${_ver_sql}" "_apex_registry"
	_rc=$?

	if (( _rc > 0 )); then
		echo "FATAL: Unable to get APEX registry state"
		dump_stack
		return $_rc
	fi

	_apex_registry="${_apex_registry//[[:space:]]/}"
	if [[ -z "${_apex_registry}" ]]; then
		_db_apex_version="NotInstalled"
		_db_apex_status="NotInstalled"
		_db_apex_schema=""
	else
		IFS='|' read -r _db_apex_version _db_apex_status _db_apex_schema <<< "${_apex_registry}"
		if [[ "${_db_apex_version}" == "-" ]]; then
			_db_apex_version="NotInstalled"
		else
			_db_apex_version=${_db_apex_version//[^0-9.]/}
		fi
		[[ "${_db_apex_status}" == "-" ]] && _db_apex_status="UNKNOWN"
		[[ "${_db_apex_schema}" == "-" ]] && _db_apex_schema=""
	fi

	if [[ "${_db_apex_status}" == "NotInstalled" ]]; then
		local -r _schema_sql="
			SELECT LISTAGG(USERNAME, ',') WITHIN GROUP (ORDER BY USERNAME)
			  FROM DBA_USERS
			 WHERE REGEXP_LIKE(USERNAME, '^APEX_[0-9]+$');"
		local _apex_schemas=""
		run_sql "${_schema_sql}" "_apex_schemas"
		_rc=$?
		if (( _rc > 0 )); then
			echo "FATAL: Unable to check APEX schemas"
			dump_stack
			return $_rc
		fi
		_apex_schemas="${_apex_schemas//[[:space:]]/}"
		if [[ -n "${_apex_schemas}" ]]; then
			_db_apex_status="PARTIAL"
			_db_apex_schema="${_apex_schemas}"
		fi
	fi

	echo "Database APEX Version: ${_db_apex_version}"
	echo "Database APEX Status : ${_db_apex_status}"
	echo "Database APEX Schema : ${_db_apex_schema}"

	return $_rc
}

#------------------------------------------------------------------------------
function get_apex_action(){
        local -r _db_apex_version="${1}"
        local -r _db_apex_status="${2}"
        local -r _db_apex_schema="${3}"
        local -n _action="${4}"
        local -i _rc=0

	sub "APEX installation check"

	_action="error"
	if [[ "${_db_apex_status}" == "NotInstalled" ]]; then
                echo "Installing APEX ${APEX_VER}"
                _action="install"
        elif [[ "${_db_apex_status}" != "VALID" ]]; then
                echo "FATAL: APEX registry status is ${_db_apex_status}; schema \"${_db_apex_schema}\" requires cleanup before install or upgrade"
                return 1
        elif [[ ( -z "${_db_apex_version}" ) || ( "${_db_apex_version}" == "NotInstalled" ) ]]; then
                echo "FATAL: APEX registry status is VALID but version is not available"
                return 1
        elif apex_compare_versions "${_db_apex_version}" "${APEX_VER}"; then
                echo "Upgrading from ${_db_apex_version} to ${APEX_VER}"
                _action="upgrade"
        else
                echo "No Installation/Upgrade Required"
                _action="none"
        fi

	return $_rc
}

#------------------------------------------------------------------------------
function check_apex_installation_version(){

    sub "APEX installation files"

   	if [[ ! (-f ${APEX_VERSION_TXT}) ]]; then
		echo "APEX installation files not found"
		return 1
	fi

	APEX_VER=$(cat "${APEX_VERSION_TXT}"|grep Version|cut -f2 -d:|tr -d '[:space:]')
	echo "APEX_VER: ${APEX_VER}"
}

#------------------------------------------------------------------------------
function apex_external(){
	sub "APEX external"

	if [[ ${external_apex} != "true" ]]; then
		echo "APEX external disabled"
		return 0
	fi

    id
	df -h "$APEX_INSTALL"
	ls -ld "$APEX_INSTALL"
	ls -l "$APEX_INSTALL"
	ls -l "${APEX_VERSION_TXT}"
    echo test >> "$APEX_INSTALL/test.txt"
	ls -l "$APEX_INSTALL/test.txt"

    while true
    do
            date +"%Y-%m-%d %H:%M:%S"
            if [[ -f ${APEX_VERSION_TXT} ]]
            then
              echo Found images/apex_version.txt
			  break
            else
              if [[ -f ${APEX_INSTALL}/apex.zip ]]
              then
			    date
                echo "Found ${APEX_INSTALL}/apex.zip, extracting ..."
                cd "${APEX_INSTALL}" || return
                jar xf apex.zip
                mv "${APEX_INSTALL}/apex/"* "${APEX_INSTALL}"
				date
				echo completed
              else
			    date
                echo "Missing ${APEX_INSTALL}/apex.zip, manually copy apex.zip in ${APEX_INSTALL} on the init container of the pod"
				echo "e.g. kubectl cp /tmp/apex.zip ordssrvs-697c5698d9-q8gxf:/opt/oracle/apex/ -n testcase -c ordssrvs-init"
                sleep 5
              fi
            fi
    done

}

#------------------------------------------------------------------------------
function apex_upgrade() {
	local -r _upgrade_key="${1}"
	local -i _rc=0

	sub "APEX Installation/Upgrade"

	if [[ -z "${APEX_INSTALL}" ]]; then
		echo "ERROR: APEX_INSTALL not set"
		return 1
	fi	

	if [[ ! ( -f ${APEX_INSTALL}/apexins.sql ) ]]; then
		echo "ERROR: ${APEX_INSTALL}/apexins.sql not found"
		return 1
	fi


	if [[ "${!_upgrade_key}" = "true" ]]; then
		echo "Starting Installation of APEX"
		cd "${APEX_INSTALL}" || return 1
		SEC=${config["dbpassword"]}
		local -r _install_sql="@apxsilentins.sql SYSAUX SYSAUX TEMP /i/ $SEC $SEC $SEC $SEC"
		run_sql_stream "${_install_sql}"
		_rc=$?
	fi

	return $_rc
}

#------------------------------------------------------------------------------
function apex_housekeeping(){
	local db_apex_version=""
	local db_apex_status=""
	local db_apex_schema=""
	local db_apex_action=""
	local -i rc=0

	# check database APEX version regardless of APEX parameters
	get_apex_version "db_apex_version" "db_apex_status" "db_apex_schema"
        if [[ -z "${db_apex_version}" ]]; then
                echo "FATAL: Unable to get APEX Version for pool \"${pool_name}\""
                return 1
        fi

	# check if apex upgrade is enabled
        if [[ "${apex_upgrade}" != "true" ]]; then
                echo "APEX Install/Upgrade not requested for pool \"${pool_name}\""
                return 0
	fi

	# get suggested action
        get_apex_action "${db_apex_version}" "${db_apex_status}" "${db_apex_schema}" "db_apex_action"
	rc=$?
        if (( rc > 0 )) || [[ -z "${db_apex_action}" ]]; then
                echo "FATAL: Unable to get APEX suggested action for pool \"${pool_name}\""
                return 1
        fi

	# upgrade
        echo "APEX version : ${db_apex_version}"
        echo "APEX status  : ${db_apex_status}"
        echo "APEX schema  : ${db_apex_schema}"
        echo "APEX suggested action : ${db_apex_action}"
        if [[ ${db_apex_action} != "none" ]]; then
                apex_upgrade "${pool_prefix}_autoupgrade_apex"
				rc=$?
                if (( rc > 0 )); then
                        echo "FATAL: Unable to ${db_apex_action} APEX for pool \"${pool_name}\""
			return 1
                fi
        fi


}



#------------------------------------------------------------------------------
function pool_parameters(){

	sub "Pool parameters"
    apex_upgrade_var=${pool_prefix}_autoupgrade_apex
    apex_upgrade=${!apex_upgrade_var}
	[[ -z "$apex_upgrade" ]] && apex_upgrade=false
    echo "${pool_name} - autoupgrade_apex  : ${apex_upgrade}"

    ords_upgrade_var=${pool_prefix}_autoupgrade_ords
    ords_upgrade=${!ords_upgrade_var}
	[[ -z "$ords_upgrade" ]] && ords_upgrade=false
    echo "${pool_name} - autoupgrade_ords  : ${ords_upgrade}"


}

pool_admin_setup(){

	sub "Admin Setup"

	_connect=""
	prepare_pool_connect_string _connect "${config[dbconnectiontype]}" "${config[dbadminuser]}" "${config[dbadminuserpassword]}"
    config[connect]=${_connect}
	if [[ -z "${config[connect]}" ]]; then
		echo "Unable to get admin database connect string for pool \"${pool_name}\""
        dump_stack
		pool_exit[${pool_name}]=1
		return 1
	fi

	is_adb=false
	check_adb "is_adb"
	rc=$?
	if (( rc > 0 )); then
		pool_exit[${pool_name}]=1
		return 1
	fi

	if (( is_adb )); then
		# Create ORDS User
		echo "Processing ADB in Pool: ${pool_name}"
		create_adb_user "${pool_name}"
		rc=$?
		if (( rc > 0 )); then
			echo "FATAL: unable to create/configure ADB ORDS user for pool \"${pool_name}\""
			pool_exit[${pool_name}]=1
			return ${rc}
		fi
		return 0
	fi	

	# not ADB

	# APEX 
	apex_housekeeping
	rc=$?
	if (( rc > 0 )); then
		echo "FATAL: unable to manage APEX configuration for pool \"${pool_name}\""
		dump_stack
		pool_exit[${pool_name}]=1
		return 1
	fi

	# database ORDS 
	if [[ ${ords_upgrade} == "true" ]]; then
		ords_upgrade "${pool_name}"
		rc=$?
		if (( rc > 0 )); then
			echo "FATAL: Unable to perform requested ORDS install/upgrade on pool \"${pool_name}\""
			pool_exit[${pool_name}]=1
			dump_stack
			return 1
		fi	
	else
		echo "ORDS Install/Upgrade not requested for pool \"${pool_name}\""
	fi	
}

pool_check(){



	if [[ (-z ${config[dbpassword]} ) ]]
	then
	    echo "WARNING: dbpassword not set"
	fi

	_connect=""
	prepare_pool_connect_string _connect "${config[dbconnectiontype]}" "${config[dbusername]}" "${config[dbpassword]}"
	config[connect]=${_connect}
	if [[ -z ${config[connect]} ]]; then
		echo "Unable to get database connect string for pool \"${pool_name}\""
		echo "Possible wallet/tnsnames for a pool defined in a Central Configuration Server, ignoring"	
		return 0
	fi

	sub "SQL Check"
	local -r _sqlcheck="
			set lines 1000 pages 100 feed off 
			WHENEVER SQLERROR EXIT SQL.ERROR
			WHENEVER OSERROR EXIT 1
			alter session set nls_date_format='dd/mm/yyyy hh24:mi:ss';
			SELECT
				SYSDATE,
				SYS_CONTEXT('USERENV','SERVER_HOST') AS server_host,
				USER,
				SYS_CONTEXT('USERENV','INSTANCE_NAME') AS instance_name,
				SYS_CONTEXT('USERENV','CON_NAME') AS current_pdb
			  FROM dual;
			prompt  
			select banner from v\$version;
			set heading off
			SELECT 'SQLCHECK' FROM DUAL;
	"
	echo "Checking sql connection for pool ${pool_name}"
	_checkoutput=""
	run_sql "${_sqlcheck}" _checkoutput on
	_rc=$?

	echo "--------------------------------------------------------------------------------------------------"
	echo "${_checkoutput}"
	echo
	echo "--------------------------------------------------------------------------------------------------"

	if (( _rc > 0 )); then
		echo "SQL check FAILED"
		return $_rc
	fi

	# SQLcl can exit zero without connecting; require the final query result.
	if ! grep -q '^[[:space:]]*SQLCHECK[[:space:]]*$' <<< "${_checkoutput}"; then
		echo "SQL check FAILED: SQLCHECK result not returned"
		return 1
	fi

	echo "SQL Check SUCCESS"
}

pool_prefix_from_pool_name() {
  local pool_name="$1"
  local s="$pool_name"

  s="${s//-/_}"
  s="${s//./_}"

  # Replace anything not [A-Za-z0-9_] with underscore (defensive)
  s="$(printf '%s' "$s" | sed -E 's/[^A-Za-z0-9_]/_/g')"

  # (Optional) trim leading/trailing underscores – keep or drop, but match Go
  # s="$(printf '%s' "$s" | sed -E 's/^_+//; s/_+$//')"

  [[ -z "$s" ]] && s="pool"
  [[ "$s" =~ ^[0-9] ]] && s="p_${s}"

  printf '%s' "$s"
}

#------------------------------------------------------------------------------
# INIT
#------------------------------------------------------------------------------
declare -a sqlcl_env
declare -A pool_exit
sep
sub "OrdsSrvs init"
sep

global_parameters
ords_client_version

[[ -n ${instance_api_admin_user} ]] && setup_instance_api_user

[[ ${external_apex} == "true" ]] && apex_parameters
[[ ${external_apex} == "true" ]] && apex_external

# check APEX installation files version, downloaded or mounted by PVC
check_apex_installation_version

if [[ -n ${central_config_url} ]] 
then
	sub "Central Configuration Server"	
	echo "central_config_url     : ${central_config_url}"
fi

sub "Pools"
echo "Looking for pools.."

if [[ ! ( -d "${ORDS_CONFIG}/databases/" ) ]]
then
  echo "No database pools found under ${ORDS_CONFIG}/databases"
  echo "POOLERRORS 0 POOLS 0"
  echo "init end"
  exit 0
fi

ls -l "${ORDS_CONFIG}/databases/"

for pool in "${ORDS_CONFIG}/databases/"*; do
	rc=0
	pool_name=$(basename "$pool")
	
	# pool prefix for env variables
	pool_prefix="$(pool_prefix_from_pool_name "$pool_name")"

	pool_exit[${pool_name}]=0
	ords_cfg_cmd="ords --config $ORDS_CONFIG config --db-pool ${pool_name}"
    declare -A config=()

	sep
	sub "Pool ${pool_name}"
	echo "poolName: ${pool_name}"

	pool_parameters
	rc=$?
	if (( rc > 0 )); then
      pool_exit[${pool_name}]=1
      continue
    fi

	setup_credentials
	rc=$?
	if (( rc > 0 )); then
      pool_exit[${pool_name}]=1
      continue
    fi

	check_wallet_unzip_needed
	rc=$?
	if (( rc > 0 )); then
      pool_exit[${pool_name}]=1
      continue
    fi

	if [[ ${config[unzip_needed]} == "true" ]]; then
		prepare_unzipped_wallet
		rc=$?
		if (( rc > 0 )); then
			pool_exit[${pool_name}]=1
			continue
		fi
	fi

	setup_sql_environment
    rc=$?
    if (( rc > 0 )); then
       pool_exit[${pool_name}]=1
       continue
    fi

	sub "Pool Admin setup"
	echo "pool             : ${pool_name}"
	echo "dbadminuser      : ${config[dbadminuser]}"
	echo "dbconnectiontype : ${config[dbconnectiontype]}"
	if [[ -n ${config[dbadminuser]} && -n ${config[wallet_zip_path]} && -z ${config[dbusername]} && -z ${config[dbpassword]} ]]; then
		echo "WARNING: Skipping admin tasks, explicit runtime-user password not available."
	elif [[ -n ${config[dbadminuser]} ]]; then
	  pool_admin_setup
      rc=$?
	  if (( rc > 0 )); then
	    pool_exit[${pool_name}]=1
		continue
	  fi
	else
	  echo "Admin user not set, skipping admin setup"  
	fi

	# reset conncetion string after admin operations
	config[connect]=""

	sub "Pool Connection check"
	echo "pool             : ${pool_name}"
	echo "dbusername       : ${config[dbusername]}"
	echo "dbconnectiontype : ${config[dbconnectiontype]}"
	echo "cloudconfig      : ${config[cloudconfig]}"
    pool_check
    rc=$?
    if (( rc > 0 )); then
      pool_exit[${pool_name}]=1
  	  continue
	fi

done

sep
sub "Exit codes"
rc=1
pools=0
poolerrors=0
for key in "${!pool_exit[@]}"; do
    printf "Pool: %-16s Exit Code: %s\n" "${key}" "${pool_exit[${key}]}"

	pools=$(( pools + 1 ))

	# if at least one pool is ok, the return code is 0
	if (( ${pool_exit[$key]} == 0 )); then
		rc=0
	else
	  	poolerrors=$(( poolerrors + 1 ))
	fi
done

echo "hostname : ${HOSTNAME:-unknown}"
echo POOLERRORS $poolerrors POOLS $pools
echo "init end ($rc)"
exit $rc
