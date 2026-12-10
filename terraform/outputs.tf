output "message" {
    value = <<EOM
    1. Connect with OpenVPN. Be sure to download the client profile template (locally) and specify your certificate and private key.

    2. Manual IBM i configuration after provisioning (one time, from the IBM Cloud console).

       The commands below reset the QSECOFR password, accept the software license agreements, and set the
       system values so that an ACS 5250 (telnet) session can sign on.

       2a. Open the IBM i console:
           IBM Cloud console > Resources list > Power Virtual Server workspace > Virtual server instances
           > ${ibm_pi_instance.powervs_instance.pi_instance_name} > Actions > Open console.
           Sign on as QSECOFR at the console sign-on screen. If the system prompts you to change an
           expired password, enter a new one when asked and continue.

       2b. Follow the prompts to change the password (USERID: QSECOFR). Passwords must be a minimum of 15
           characters in length. You may have to IPL the system to continue.

       2c. Accept the software license agreements, if they have not been accepted already (CL command line):

           WRKSFWAGR

           Review the terms with the Display option, then accept every agreement that is not yet accepted
           using the accept option shown on the screen. Agreements already accepted need no action.

       2d. Set the system values that affect ACS 5250 sign-on (CL command line, signed on as QSECOFR):

           QAUTOVRT (required). The default is 0, which stops IBM i from creating virtual devices, so the
           Telnet session fails with ACS response code 8917 "Not authorized to object" before the sign-on
           screen appears. Allow virtual devices.

           QLMTSECOFR (optional). The default is 1, so QSECOFR, and any profile with *ALLOBJ or *SERVICE,
           can sign on only at devices it has been explicitly authorized to. Setting it to 0 allows sign-on
           from any device. This loosens security; it is acceptable for a PoC behind the VPN.

           QLMTDEVSSN (optional). The default is 1, QSECOFR only allows 1 device per session (default).
           To allow more than 1 concurrent session with the QSECOFR user, change the number of concurrent
           devices. Setting the value to 0 will allow unlimited devices. Or set a value greater than 1 to
           allow more than one device per session.

           These are security-related system values and may be locked (message CPF18C0 "cannot be changed").
           Unlock it, change it, then lock it again:

           CHGSSTSECA SECSYSVAL(*YES)
           CHGSYSVAL SYSVAL(QAUTOVRT) VALUE(100)
           CHGSYSVAL SYSVAL(QLMTSECOFR) VALUE('0')
           CHGSYSVAL SYSVAL(QLMTDEVSSN) VALUE('0')
           CHGSSTSECA SECSYSVAL(*NO)

           Verify with: DSPSYSVAL SYSVAL(QAUTOVRT) and DSPSYSVAL SYSVAL(QLMTSECOFR)

           These values are set on the IBM i LPAR itself, not by Terraform, so repeat them after
           rebuilding an LPAR.

       2e. Start the Telnet server:

           STRTCPSVR SERVER(*TELNET)

           To restart the Telnet service after IPL:

           CHGTELNA AUTOSTART(*YES)

       2f. Enable the profile for QSECOFR to logon. Be sure to include single quotes (') around the PASSWORD parameter.

           CHGUSRPRF USRPRF(QSECOFR) PASSWORD(<new_password>) PWDEXP(*NO) STATUS(*ENABLED)

       2g. Connect with ACS 5250 (while connected to OpenVPN):
           Host: ${ibm_pi_instance.powervs_instance.pi_network[0].ip_address}, Port: 23
           Leave the Workstation ID blank so IBM i creates a virtual device (QPADEV*) for the session.
           Logon with QSECOFR and the newly reset password.

    3. Enable SSH to support connection with IBM Bob.

       3a. Copy your public key for QSECOFR. The key registered with PowerVS is NOT installed for
           QSECOFR, so sshd rejects public key logon until it is added to authorized_keys. sshd also
           refuses keys if the home directory or .ssh are group/world writable (StrictModes):

           CALL QP2TERM
           mkdir -p /home/QSECOFR/.ssh
           chmod 750 /home/QSECOFR
           chmod 700 /home/QSECOFR/.ssh
           echo '<contents of your ~/.ssh/id_ed25519.pub>' >> /home/QSECOFR/.ssh/authorized_keys
           chmod 600 /home/QSECOFR/.ssh/authorized_keys
           ssh-keygen -lf /home/QSECOFR/.ssh/authorized_keys

           A 5250 session wraps long lines and can corrupt the pasted key. If the fingerprint printed by
           ssh-keygen does not match "ssh-keygen -lf ~/.ssh/id_ed25519.pub" on your workstation, rewrite the
           key in short pieces with printf '%s' '<first part>' > file, then printf '%s\n' '<rest>' >> file.

       3b. Update the sshd_config file to permit root login with QSECOFR, enable public key
           authentication, and disable password and challenge-response authentication:

           CALL QP2TERM
           cp /QOpenSys/QIBM/ProdData/SC1/OpenSSH/etc/sshd_config /tmp/sshd_config.bak
           sed -e 's/^#PermitRootLogin prohibit-password/PermitRootLogin yes/' -e 's/^#PubkeyAuthentication yes/PubkeyAuthentication yes/' -e 's/^#PasswordAuthentication yes/PasswordAuthentication no/' -e 's/^#ChallengeResponseAuthentication yes/ChallengeResponseAuthentication no/' /tmp/sshd_config.bak > /tmp/sshd_config.new
           cp /tmp/sshd_config.new /QOpenSys/QIBM/ProdData/SC1/OpenSSH/etc/sshd_config
           grep -nE 'PermitRootLogin|PubkeyAuthentication|PasswordAuthentication|ChallengeResponseAuthentication' /QOpenSys/QIBM/ProdData/SC1/OpenSSH/etc/sshd_config

           Confirm the settings sshd will use:

           /QOpenSys/QIBM/ProdData/SC1/OpenSSH/sbin/sshd -T | grep -iE 'permitrootlogin|pubkeyauthentication|passwordauthentication|kbdinteractiveauthentication'

       3c. Start the SSH server. If SSHD is already running, restart it so that it reads the
           updated sshd_config (a running sshd keeps the old settings until it is restarted):

           ENDTCPSVR SERVER(*SSHD)
           STRTCPSVR SERVER(*SSHD)

           SSHD is defined to start automatically when TCP/IP starts (at IPL). To confirm,
           run STRSQL on the 5250 session (or use ACS Run SQL Scripts), then enter the
           following statement at the SQL prompt - AUTOSTART should be *YES:

           STRSQL
           SELECT SERVER, AUTOSTART FROM QUSRSYS.QATOCSTART WHERE SERVER = '*SSHD'

       3d. SSH into the IBM i LPAR, connect from your workstation (while connected to OpenVPN):

           ssh -i ~/.ssh/id_ed25519 QSECOFR@${ibm_pi_instance.powervs_instance.pi_network[0].ip_address}

           QSECOFR over SSH is fine for administration. Do NOT use QSECOFR for IBM Bob (see 3e).

       3e. Create a profile for IBM Bob. The profile name must NOT start with the letter Q.

           IBM Bob connects through Code for IBM i, which uses Mapepire for its database connection.
           In testing, SSH to QSECOFR worked, but Mapepire refused QSECOFR with "Connection refused by
           built-in security rule", so Bob had no active IBM i connection. A profile whose name does not
           start with Q connected normally. The rule appears to refuse profile names that start with Q
           (Mapepire documents user rules, including an example that denies names starting with Q).
           Use a profile such as your own initials or a team name (for example ACRAWFORD or BOB01),
           never a Q profile.

           Passwords must be at least 15 characters (see 2b) and must not contain the profile name.
           Avoid shell and CL special characters in the password. Keep the single quotes (') so the
           password keeps its case.

           Sign on to 5250 (or the console) as QSECOFR and run, replacing <profile> and the password:

           CRTUSRPRF USRPRF(<profile>) PASSWORD('<password of 15 or more characters>') PWDEXP(*NO) USRCLS(*PGMR) SPCAUT(*NONE) INLPGM(*NONE) INLMNU(*SIGNOFF) LMTCPB(*NO) TEXT('IBM Bob developer') AUT(*EXCLUDE)

           This profile has no special authorities. Give it only the access it needs, for example with
           GRTOBJAUT on the libraries it will work in. Do not give it *ALLOBJ just to make Bob work.

           Then install the profile's SSH public key. The profile's key is separate from the QSECOFR key in 3a.
           The .ssh directory and authorized_keys must be owned by the profile, and the home directory must
           not be group or world writable, or sshd (StrictModes) rejects the key:

           CALL QP2TERM
           mkdir -p /home/<profile>/.ssh
           echo '<contents of the profile public key file, for example ~/.ssh/id_ed25519.pub>' >> /home/<profile>/.ssh/authorized_keys
           chown -R <profile> /home/<profile>/.ssh
           chmod 700 /home/<profile> /home/<profile>/.ssh
           chmod 600 /home/<profile>/.ssh/authorized_keys
           ssh-keygen -lf /home/<profile>/.ssh/authorized_keys

           As in 3a, a 5250 session wraps long lines. If the fingerprint does not match
           "ssh-keygen -lf ~/.ssh/id_ed25519.pub" on your workstation, rewrite the key in short pieces.

           Test from your workstation (while connected to OpenVPN):

           ssh -i ~/.ssh/id_ed25519 <profile>@${ibm_pi_instance.powervs_instance.pi_network[0].ip_address}

       4. Launch your local IDE, IBM Bob. Connect to the PowerVS LPAR with the folowing:
           Host or IP Address: ${ibm_pi_instance.powervs_instance.pi_network[0].ip_address}
           Port (SSH): 22
           Username: <the profile from 3e>. Do NOT use QSECOFR or any profile that starts with Q.
           Private Key: <upload the private key file, i.e. id_ed25519 from your local workstation)
           Key Passphrase (stored): <your passphrase for your private key file>

           If IBM Bob reports "Connection refused by built-in security rule", the profile name starts
           with Q. Create and use a profile as described in 3e.

       5. Shutting down safely. Stopping or restarting the instance from the PowerVS console,
           the IBM Cloud API or Terraform can power off the LPAR without a normal IBM i shutdown.
           The next IPL is then abnormal (message CPI091D "Previous ending abnormal, reason
           code 6") and can leave files such as authorized_keys or sshd host keys unsaved.
           Before stopping or restarting the instance, sign on to 5250 as QSECOFR and run:

           PWRDWNSYS OPTION(*CNTRLD) DELAY(120)

           Add RESTART(*YES) to restart (IPL) the LPAR instead of powering it off. Wait for the
           LPAR status in PowerVS to show SHUTOFF before making changes to the instance.

    EOM
}

output "secrets_vpe_ip" {
  description = "Private IP of the Secrets Manager VPE, and the /etc/hosts line an administrator needs (once the VPN server route to this IP exists)"
  value       = "${ibm_is_virtual_endpoint_gateway.secrets_vpe.ips[0].address} ${data.ibm_resource_instance.secrets_manager.guid}.private.${var.region}.secrets-manager.appdomain.cloud"
}
