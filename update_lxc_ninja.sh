#!/bin/bash

# ==============================================================================
# SCRIPT DE UPDATE LXC (Ninja Mode - Fără confirmări manuale)
# Pornește LXC -> Update Silențios -> Pune Tag cu Data -> Oprește LXC
# ==============================================================================

# Verificăm dacă utilizatorul a introdus ID-ul containerului (ex: ./update_lxc_ninja.sh 105)
if [ -z "$1" ]; then
    echo "❌ Eroare: Nu ai introdus ID-ul containerului!"
    echo "💡 Utilizare: $0 <VMID> (Exemplu: $0 105)"
    exit 1
fi

VMID=$1
DATE=$(date +%Y-%m-%d)
NEW_TAG="upd-$DATE"

echo "=================================================="
echo "🔄 Începem procedura de update pentru LXC $VMID"
echo "=================================================="

# Verificăm dacă containerul există în Proxmox
if ! pct status $VMID > /dev/null 2>&1; then
    echo "❌ Eroare: Containerul LXC $VMID nu există pe acest server!"
    exit 1
fi

# Citim statusul inițial (running sau stopped) ca să știm cum îl lăsăm la final
STATUS=$(pct status $VMID | awk '{print $2}')
echo "📌 Status inițial LXC $VMID: $STATUS"

# 1. Pornim containerul dacă este oprit
if [ "$STATUS" == "stopped" ]; then
    echo "🚀 Pornim containerul $VMID..."
    pct start $VMID
    
    # Îi dăm 10 secunde să-și ia IP prin DHCP și să ridice serviciile (DNS)
    echo "⏳ Așteptăm 10 secunde pentru inițializarea rețelei..."
    sleep 10
fi

# ==============================================================================
# 2. UPDATE SILENȚIOS (Fără ecrane de login, fără întrebări Y/N)
# ==============================================================================
echo "📦 Rulăm APT update & upgrade în modul silențios..."

# Aceste variabile forțează apt-get să nu pună întrebări și să păstreze configurările vechi
# (Sărit peste ecrane albastre și confirmări)
pct exec $VMID -- bash -c "export DEBIAN_FRONTEND=noninteractive; \
    apt-get update -qq && \
    apt-get upgrade -yq -o Dpkg::Options::=\"--force-confdef\" -o Dpkg::Options::=\"--force-confold\" && \
    apt-get autoremove -yq && \
    apt-get clean"

echo "✅ Update finalizat în interiorul LXC $VMID."

# ==============================================================================
# 3. GESTIONAREA TAG-URILOR (Să arate frumos în interfața web)
# ==============================================================================
echo "🏷️ Actualizăm tag-urile containerului..."

# Citim tag-urile curente ale containerului (dacă există)
CURRENT_TAGS=$(pct config $VMID | grep "^tags:" | awk '{print $2}')

if [ -z "$CURRENT_TAGS" ]; then
    # Dacă nu avea niciun tag, îl punem direct pe cel nou
    FINAL_TAGS="$NEW_TAG"
else
    # Curățăm tag-urile vechi care încep cu 'upd-' (ca să nu avem 100 de tag-uri cu date)
    # Păstrăm alte tag-uri (gen 'jocuri', 'vpn') și îl adăugăm pe cel nou la final
    CLEANED_TAGS=$(echo "$CURRENT_TAGS" | tr ',' '\n' | grep -v "^upd-" | tr '\n' ',' | sed 's/,$//')
    
    if [ -z "$CLEANED_TAGS" ]; then
        FINAL_TAGS="$NEW_TAG"
    else
        FINAL_TAGS="$CLEANED_TAGS,$NEW_TAG"
    fi
fi

# Aplicăm noul string de tag-uri în configurația Proxmox
pct set $VMID -tags "$FINAL_TAGS"
echo "✅ Tag nou setat în Proxmox: $FINAL_TAGS"

# ==============================================================================
# 4. RESTAURARE STATUS (Îl oprim doar dacă l-am găsit oprit inițial)
# ==============================================================================
if [ "$STATUS" == "stopped" ]; then
    echo "🛑 Oprim containerul $VMID înapoi la starea inițială..."
    pct stop $VMID
else
    echo "⚡ Containerul era deja pornit, îl lăsăm să ruleze în continuare."
fi

echo "=================================================="
echo "🎉 Procedură completă cu succes pentru LXC $VMID!"
echo "=================================================="
exit 0
