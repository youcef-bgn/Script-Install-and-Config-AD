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


# CRÉATION DES UNITÉS D'ORGANISATION
Write-Host "[+] Création des Unités d'Organisation..."
foreach ($OU in $OUList) {
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$OU'" -ErrorAction SilentlyContinue)) {
        New-ADOrganizationalUnit -Name (($OU -split ",")[0] -replace "OU=", "") -Path (($OU -replace "OU=[^,]+,", "") )
        Write-Host "  -> OU créée : $OU"
    } else {
        Write-Host "  -> OU déjà existante : $OU"
    }
}

# CRÉATION DES UTILISATEURS
Write-Host "[+] Création des utilisateurs..."
foreach ($User in $Utilisateurs) {
 if (-not (Get-ADUser -Filter "SamAccountName -eq '$User'" -ErrorAction SilentlyContinue)) {
        $SecureUserPass = ConvertTo-SecureString $MotDePasseUtilisateur -AsPlainText -Force
        New-ADUser -Name $User -AccountPassword $SecureUserPass -Enabled $true -Path "OU=utilisateurs,DC=monreseau,DC=local"
        Write-Host "  -> Utilisateur créé : $User"
    } else {
        Write-Host "  -> Utilisateur déjà existant : $User"
    }
}

# CRÉATION DU GROUPE
Write-Host "[+] Création du groupe $Groupe..."
if (-not (Get-ADGroup -Filter "Name -eq '$Groupe'" -ErrorAction SilentlyContinue)) {
    New-ADGroup -Name $Groupe -GroupScope Global -Path "OU=groupes,DC=monreseau,DC=local"
    Write-Host "  -> Groupe créé."
} else {
    Write-Host "  -> Groupe déjà existant."
}

# CRÉATION ET PARTAGE DU DOSSIER
Write-Host "[+] Création et partage du dossier $SharedFolder..."
if (-not (Test-Path $SharedFolder)) {
    New-Item -Path $SharedFolder -ItemType Directory | Out-Null
    Write-Host "  -> Dossier créé."
} else {
    Write-Host "  -> Dossier déjà existant."
}

# Création du partage SMB
if (-not (Get-SmbShare -Name $ShareName -ErrorAction SilentlyContinue)) {
    try {
        New-SmbShare -Name $ShareName -Path $SharedFolder -FullAccess "Tout le monde"
        Write-Host "  -> Partage SMB créé."
    } catch {
        Write-Host "  [ERREUR] Impossible de créer le partage : $_"
    }
} else {
    Write-Host "  -> Partage SMB déjà existant."
}

# DÉSACTIVER LE PARE-FEU (pour test)
Write-Host "[+] Désactivation du pare-feu pour les tests..."
Set-NetFirewallProfile -Profile Domain,Public,Private -Enabled False

Write-Host "[✓] Configuration terminée. Redémarre le serveur si nécessaire"