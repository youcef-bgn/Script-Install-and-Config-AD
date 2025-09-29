# VARIABLES - À MODIFIER
$IP = "10.0.2.10" # A MODIFIER
$DNSServer = "10.0.2.15" # A MODIFIER si ce n’est pas le serveur lui-même
$Mask = "255.255.255.0" # A MODIFIER
$Gateway = "10.0.2.2" # A MODIFIER
$InterfaceAlias = "Ethernet" # A MODIFIER

$NomMachine = "srv-script" # A MODIFIER
$Domaine = "monreseau.local" # A MODIFIER
$Netbios = "MONRESEAU" # A MODIFIER
$MotDePasseAdmin = "motdepasse123" # A MODIFIER

$OUList = @("OU=groupes,DC=monreseau,DC=local", "OU=utilisateurs,DC=monreseau,DC=local")
$Utilisateurs = @("user_script_1", "user_script_2")
$MotDePasseUtilisateur = "motdepasse123" # A MODIFIER
$Groupe = "groupe_script" # A MODIFIER
$SharedFolder = "C:\dossier_script" # A MODIFIER
$ShareName = "dossier_script" # A MODIFIER

#GESTION DU FICHIER FLAG
$ScriptPath = $MyInvocation.MyCommand.Definition
$FlagPath = "C:\Temp\post-reboot.flag"

# Si le fichier flag existe : suppression du script de démarrage + suppression du flag
if (Test-Path $FlagPath) {
    Write-Host "[*] Relance post-redémarrage détectée. On nettoie..."
    Remove-ItemProperty -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "AutoRunScript" -ErrorAction SilentlyContinue
    Remove-Item -Path $FlagPath -Force -ErrorAction SilentlyContinue
} else {
    # Si on est AVANT redémarrage : on prépare la relance automatique une seule fois
    if ($env:COMPUTERNAME -ne $NomMachine) {
        Write-Host "[*] Préparation de la relance automatique après redémarrage..."
        New-Item -Path "C:\Temp" -ItemType Directory -Force | Out-Null
        New-Item -Path $FlagPath -ItemType File -Force | Out-Null

        # On ajoute une entrée dans la base de registre pour relancer le script une fois
        Set-ItemProperty -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "AutoRunScript" -Value "powershell -ExecutionPolicy Bypass -File `"$ScriptPath`""
    }
}



# MISE EN IP FIXE
Write-Host "[+] Configuration de l'adresse IP statique..."
$existingIP = Get-NetIPAddress -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -ErrorAction SilentlyContinue
if (-not ($existingIP | Where-Object {$_.IPAddress -eq $IP})) {
    New-NetIPAddress -InterfaceAlias $InterfaceAlias -IPAddress $IP -PrefixLength 24 -DefaultGateway $Gateway
    Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses $IP
    Write-Host "[✓] Adresse IP configurée."
} else {
    Write-Host "[!] IP déjà configurée."
}

# RENOMMAGE
Write-Host "[+] Renommage du serveur..."
if ($env:COMPUTERNAME -ne $NomMachine) {
    Rename-Computer -NewName $NomMachine -Force -Restart
    return
} else {
    Write-Host "[!] Le nom du serveur est déjà correct."
}

# INSTALLATION DES RÔLES
Write-Host "[+] Installation des rôles AD DS et DNS..."
$roles = Get-WindowsFeature
if (-not ($roles | Where-Object {$_.Name -eq "AD-Domain-Services" -and $_.InstallState -eq "Installed"})) {
    Install-WindowsFeature -Name AD-Domain-Services, DNS -IncludeManagementTools
    Write-Host "[✓] Rôles installés."
} else {
    Write-Host "[!] Rôles déjà installés."
}

# PROMOTION EN CONTRÔLEUR DE DOMAINE
Write-Host "[+] Promotion en contrôleur de domaine..."
if (-not (Test-Path "C:\Windows\NTDS")) {

    # PRÉPARATION AU REDÉMARRAGE AUTOMATIQUE
    Write-Host "[*] Préparation à la relance post-redémarrage..."
    New-Item -Path "C:\Temp" -ItemType Directory -Force | Out-Null
    New-Item -Path $FlagPath -ItemType File -Force | Out-Null
    Set-ItemProperty -Path "HKLM:\Software\Microsoft\Windows\CurrentVersion\Run" -Name "AutoRunScript" -Value "powershell -NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""

    $SecurePass = ConvertTo-SecureString $MotDePasseAdmin -AsPlainText -Force
    Install-ADDSForest -DomainName $Domaine -DomainNetbiosName $Netbios -SafeModeAdministratorPassword $SecurePass -InstallDNS -Force
    return
} else {
    Write-Host "[!] Domaine déjà existant."
}

# DÉSACTIVER LE PARE-FEU (pour test)
Write-Host "[+] Désactivation du pare-feu pour les tests..."
Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False


Write-Host "[✓] Configuration terminée. Redémarre le serveur si nécessaire"
