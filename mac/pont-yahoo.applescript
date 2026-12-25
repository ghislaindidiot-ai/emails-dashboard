-- PontYahoo : relie l'app Mail du Mac (compte Yahoo) au tableau de bord.
-- Toutes les 10 minutes :
--   1. récupère les actions Lu / Corbeille / Spam cochées dans le tableau de bord et les applique dans Mail ;
--   2. envoie la liste des emails Yahoo non lus au Google Sheet (onglet « Yahoo »).
-- L'adresse du pont (Google Apps Script) est demandée au premier lancement
-- et rangée dans ~/Library/Application Support/PontYahoo/adresse.txt

property MINUTES : 10
property MAX_EMAILS : 30

on run
	my adressePont()
	my cycle()
end run

on idle
	my cycle()
	return MINUTES * 60
end idle

-- Un clic sur l'icône PontYahoo du Dock lance une ronde tout de suite.
on reopen
	my cycle()
end reopen

on cycle()
	my noter("début de ronde")
	try
		my faireActions()
	on error msg
		my noter("ERREUR actions : " & msg)
	end try
	try
		my envoyerNonLus()
	on error msg
		my noter("ERREUR envoi : " & msg)
	end try
	my noter("fin de ronde")
end cycle

-- Journal : ~/Library/Application Support/PontYahoo/journal.txt (les 200 dernières lignes)
on noter(t)
	try
		set f to my dossierReglages() & "journal.txt"
		do shell script "echo \"$(date '+%d/%m %H:%M:%S') \"" & quoted form of (t as text) & " >> " & quoted form of f & "; tail -n 200 " & quoted form of f & " > " & quoted form of (f & ".tmp") & " && mv " & quoted form of (f & ".tmp") & " " & quoted form of f
	end try
end noter

-- ---------- Réglage ----------
on dossierReglages()
	set d to (POSIX path of (path to application support folder from user domain)) & "PontYahoo/"
	do shell script "mkdir -p " & quoted form of d
	return d
end dossierReglages

on adressePont()
	set f to my dossierReglages() & "adresse.txt"
	try
		set a to do shell script "cat " & quoted form of f
		if a starts with "https://" then return a
	end try
	set r to display dialog "Collez ici l'adresse du pont Yahoo (elle commence par https://script.google.com/…) :" default answer "" with title "PontYahoo" buttons {"Annuler", "Enregistrer"} default button "Enregistrer"
	set a to text returned of r
	do shell script "printf %s " & quoted form of a & " > " & quoted form of f
	return a
end adressePont

-- ---------- Mail ----------
on compteYahoo()
	tell application "Mail"
		repeat with c in accounts
			set adr to ""
			try
				set adr to (email addresses of c) as text
			end try
			if (adr contains "yahoo") or (adr contains "ymail") or ((name of c) contains "Yahoo") then return contents of c
		end repeat
	end tell
	error "Compte Yahoo introuvable dans Mail"
end compteYahoo

on trouverBoite(c, noms)
	tell application "Mail"
		repeat with n in noms
			if exists mailbox (n as text) of c then return mailbox (n as text) of c
		end repeat
	end tell
	return missing value
end trouverBoite

on boiteReception(c)
	set b to my trouverBoite(c, {"INBOX", "Inbox", "Boîte de réception"})
	if b is missing value then error "Boîte de réception Yahoo introuvable"
	return b
end boiteReception

on nettoyer(t)
	-- remplace tous les retours à la ligne (y compris CR+LF) et caractères invisibles par des espaces
	set t to t as text
	set AppleScript's text item delimiters to " "
	set t to (paragraphs of t) as text
	set AppleScript's text item delimiters to {tab, linefeed, return, character id 65532, character id 8203, character id 8204, character id 8205, character id 160, character id 133, character id 11, character id 12}
	set morceaux to text items of t
	set AppleScript's text item delimiters to " "
	set t to morceaux as text
	set AppleScript's text item delimiters to ""
	return t
end nettoyer

-- ---------- 1. Actions venues du tableau de bord ----------
on faireActions()
	set pont to my adressePont()
	set rep to do shell script "curl -sL --max-time 60 " & quoted form of (pont & "&action=attente")
	set lignes to paragraphs of rep
	if (count of lignes) < 2 or item 1 of lignes is not "OK" then return
	set c to my compteYahoo()
	set ib to my boiteReception(c)
	set spam to my trouverBoite(c, {"Bulk", "Bulk Mail", "Indésirables", "Spam", "Courrier indésirable"})
	repeat with i from 2 to count of lignes
		set l to item i of lignes
		if l contains tab then
			set AppleScript's text item delimiters to tab
			set act to text item 1 of l
			set ident to text item 2 of l
			set AppleScript's text item delimiters to ""
			my noter("action " & act & " sur " & ident)
			try
				tell application "Mail"
					set m to first message of ib whose message id is ident
					if act is "lu" then
						set read status of m to true
					else if act is "corbeille" then
						delete m
					else if act is "spam" then
						set junk mail status of m to true
						if spam is not missing value then move m to spam
					end if
				end tell
				my noter("  -> fait")
			on error msg
				my noter("  -> ECHEC : " & msg)
			end try
		end if
	end repeat
end faireActions

-- ---------- 2. Emails non lus vers le Google Sheet ----------
on envoyerNonLus()
	set pont to my adressePont()
	set c to my compteYahoo()
	set ib to my boiteReception(c)
	set texteLignes to ""
	tell application "Mail"
		set msgs to (messages of ib whose read status is false)
		set n to count of msgs
		if n > MAX_EMAILS then set n to MAX_EMAILS
		repeat with i from 1 to n
			set m to item i of msgs
			try
				set expediteur to extract name from (sender of m)
				if expediteur is "" then set expediteur to extract address from (sender of m)
			on error
				set expediteur to ""
			end try
			set obj to ""
			try
				set obj to subject of m
			end try
			set quand to ""
			try
				set quand to (date received of m) as «class isot» as string
			end try
			set extrait to ""
			try
				set contenu to content of m
				if (length of contenu) > 600 then set contenu to text 1 thru 600 of contenu
				set extrait to contenu
			end try
			set ident to message id of m
			set texteLignes to texteLignes & "Yahoo" & tab & my nettoyer(expediteur) & tab & my nettoyer(obj) & tab & quand & tab & my nettoyer(extrait) & tab & my nettoyer(ident) & tab & "https://mail.yahoo.com/d/folders/1" & linefeed
		end repeat
	end tell
	set f to my dossierReglages() & "envoi.txt"
	set fh to open for access (POSIX file f) with write permission
	set eof fh to 0
	write texteLignes to fh as «class utf8»
	close access fh
	do shell script "curl -sL --max-time 60 --data-urlencode action=sync --data-urlencode lignes@" & quoted form of f & " " & quoted form of pont
end envoyerNonLus
