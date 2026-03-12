#!/bin/bash

# Script de instalación y configuración de Redis Sentinel - Nodo 3 (Replica)
# Uso: ./install-node3-replica.sh <IP_NODO1> <IP_NODO2> <IP_NODO3> [VIP]

set -e

# Verificar que se proporcionen los parámetros necesarios
if [ $# -lt 3 ]; then
    echo "Uso: $0 <IP_NODO1> <IP_NODO2> <IP_NODO3> [VIP]"
    echo "Ejemplo: $0 192.168.1.10 192.168.1.11 192.168.1.12 192.168.1.100"
    exit 1
fi

NODE1_IP=$1
NODE2_IP=$2
NODE3_IP=$3
VIP=${4:-""}
REDIS_PASSWORD="${REDIS_PASSWORD:-D3f4ul7}"

echo "=========================================="
echo "Instalación Redis Sentinel - Nodo 3 (Replica)"
echo "IP Nodo 1: $NODE1_IP"
echo "IP Nodo 2: $NODE2_IP"
echo "IP Nodo 3: $NODE3_IP"
echo "VIP: ${VIP:-No configurada}"
echo "=========================================="

# Actualizar sistema
#echo "Actualizando sistema..."
#yum update -y

# Instalar dependencias
echo "Instalando dependencias..."

# Detectar versión del sistema
OS_VERSION=$(grep -oP '(?<=release )\d+' /etc/redhat-release 2>/dev/null || echo "0")

# Intentar instalar EPEL de manera condicional
if ! rpm -q epel-release >/dev/null 2>&1; then
    echo "EPEL no está instalado, intentando instalarlo..."
    if yum install -y epel-release 2>/dev/null; then
        echo "EPEL instalado correctamente desde repositorio"
    elif [ "$OS_VERSION" -ge 9 ]; then
        echo "Instalando EPEL desde RPM directo para RHEL 9..."
        yum install -y https://dl.fedoraproject.org/pub/epel/epel-release-latest-9.noarch.rpm || echo "ADVERTENCIA: No se pudo instalar EPEL, continuando sin él..."
    elif [ "$OS_VERSION" -eq 8 ]; then
        echo "Instalando EPEL desde RPM directo para RHEL 8..."
        yum install -y https://dl.fedoraproject.org/pub/epel/epel-release-latest-8.noarch.rpm || echo "ADVERTENCIA: No se pudo instalar EPEL, continuando sin él..."
    elif [ "$OS_VERSION" -eq 7 ]; then
        echo "Instalando EPEL desde RPM directo para RHEL 7..."
        yum install -y https://dl.fedoraproject.org/pub/epel/epel-release-latest-7.noarch.rpm || echo "ADVERTENCIA: No se pudo instalar EPEL, continuando sin él..."
    else
        echo "ADVERTENCIA: No se pudo determinar la versión del sistema o instalar EPEL, continuando sin él..."
    fi
else
    echo "EPEL ya está instalado"
fi

# Instalar paquetes necesarios
echo "Instalando Redis, Keepalived y dependencias..."
if ! yum install -y redis keepalived wget gcc make 2>/dev/null; then
    echo "ERROR: No se pudieron instalar los paquetes necesarios"
    echo ""
    echo "Verificando disponibilidad de paquetes:"
    yum list available redis keepalived 2>&1 | head -10
    echo ""
    
    # Verificar específicamente Redis
    if ! yum list available redis 2>/dev/null | grep -q "^redis\."; then
        echo "ERROR: Redis no está disponible en los repositorios configurados"
        echo "Por favor, instale Redis manualmente antes de continuar"
        echo "O configure los repositorios necesarios (EPEL, etc.)"
        exit 1
    fi
    
    # Verificar Keepalived
    if ! yum list available keepalived 2>/dev/null | grep -q "^keepalived\."; then
        echo "ERROR: Keepalived no está disponible en los repositorios configurados"
        echo "Por favor, instale Keepalived manualmente antes de continuar"
        exit 1
    fi
    
    echo "ERROR: No se pudo instalar los paquetes. Por favor, instálelos manualmente"
    exit 1
fi

# Verificar que Redis se instaló correctamente
if ! command -v redis-server >/dev/null 2>&1; then
    echo "ERROR: Redis no se instaló correctamente"
    echo "Por favor, instale Redis manualmente antes de continuar"
    exit 1
fi

# Crear directorios de configuración
mkdir -p /etc/redis
mkdir -p /var/log/redis
mkdir -p /var/lib/redis

# Configurar permisos para directorios de Redis
chown redis:redis /var/lib/redis 2>/dev/null || chown root:root /var/lib/redis
chown redis:redis /var/log/redis 2>/dev/null || chown root:root /var/log/redis
chmod 755 /var/lib/redis
chmod 755 /var/log/redis

# Configurar Redis Replica
echo "Configurando Redis como Replica..."
# Usar 0.0.0.0 para escuchar en todas las interfaces (incluye VIP cuando se asigne)
cat > /etc/redis/redis.conf <<EOF
# Configuración Redis Replica
bind 0.0.0.0
port 6379
protected-mode yes
requirepass $REDIS_PASSWORD
masterauth $REDIS_PASSWORD

# Replicación desde Nodo 1
replicaof $NODE1_IP 6379

# Persistencia
save 900 1
save 300 10
save 60 10000
dir /var/lib/redis
dbfilename dump.rdb

# Logs
logfile /var/log/redis/redis.log
loglevel notice

# Replicación
replica-serve-stale-data yes
replica-read-only yes

# Configuración de red
tcp-backlog 511
timeout 0
tcp-keepalive 300

# Memoria
maxmemory 2gb
maxmemory-policy allkeys-lru
EOF

# Configurar Sentinel
echo "Configurando Sentinel..."
cat > /etc/redis/sentinel.conf <<EOF
# Configuración Sentinel
port 26379
bind $NODE3_IP 127.0.0.1
protected-mode no

# Directorio de trabajo
dir /tmp

# Logs
logfile /var/log/redis/sentinel.log
loglevel notice

# Monitoreo del master
sentinel monitor mymaster $NODE1_IP 6379 2
sentinel auth-pass mymaster $REDIS_PASSWORD
sentinel down-after-milliseconds mymaster 5000
sentinel parallel-syncs mymaster 1
sentinel failover-timeout mymaster 10000

# Configuración de quórum
sentinel deny-scripts-reconfig yes
EOF

# Configurar Keepalived (si se proporciona VIP)
if [ -n "$VIP" ]; then
    echo "Configurando Keepalived con VIP: $VIP"
    
    # Detectar interfaz de red automáticamente
    echo "Detectando interfaz de red..."
    
    # Método 1: Buscar interfaz que tiene la IP del nodo
    NETWORK_INTERFACE=$(ip -o addr show | grep "inet $NODE3_IP" | awk '{print $2}' | head -1)
    
    # Método 2: Si no se encuentra, usar la ruta por defecto
    if [ -z "$NETWORK_INTERFACE" ]; then
        NETWORK_INTERFACE=$(ip route | grep default | awk '{print $5}' | head -1)
    fi
    
    # Método 3: Buscar primera interfaz ethernet activa (excluyendo lo)
    if [ -z "$NETWORK_INTERFACE" ]; then
        NETWORK_INTERFACE=$(ip -o link show | grep -v "lo:" | grep -E "state UP" | awk -F': ' '{print $2}' | head -1)
    fi
    
    # Método 4: Último fallback - cualquier interfaz ethernet
    if [ -z "$NETWORK_INTERFACE" ]; then
        NETWORK_INTERFACE=$(ip -o link show | grep -v "lo:" | grep -E "(eth|ens|enp|eno|em)" | awk -F': ' '{print $2}' | head -1)
    fi
    
    # Validar que la interfaz existe
    if [ -z "$NETWORK_INTERFACE" ] || ! ip link show "$NETWORK_INTERFACE" >/dev/null 2>&1; then
        echo "ERROR: No se pudo detectar una interfaz de red válida."
        echo "Interfaces disponibles:"
        ip -o link show | grep -v "lo:" | awk -F': ' '{print "  - " $2}'
        echo "Por favor, especifique la interfaz manualmente editando /etc/keepalived/keepalived.conf"
        exit 1
    fi
    
    echo "Interfaz de red detectada: $NETWORK_INTERFACE"
    echo "Verificando que la interfaz está activa..."
    if ! ip link show "$NETWORK_INTERFACE" | grep -q "state UP"; then
        echo "ADVERTENCIA: La interfaz $NETWORK_INTERFACE no está UP, intentando activarla..."
        ip link set "$NETWORK_INTERFACE" up || echo "No se pudo activar la interfaz automáticamente"
    fi
    
    # Crear script de verificación chk_redis mejorado
    echo "Creando script de verificación chk_redis..."
    # Crear archivo con contraseña de Redis para Keepalived
    echo "Creando archivo redis.pass para Keepalived..."
    echo "$REDIS_PASSWORD" > /etc/keepalived/redis.pass
    chmod 600 /etc/keepalived/redis.pass
    chown root:root /etc/keepalived/redis.pass
    echo "✓ Archivo redis.pass creado"
    
    cat > /etc/keepalived/chk_redis.sh <<'CHKEOF'
#!/bin/bash
# Script de verificación de Redis para Keepalived
# Verifica que Redis es master antes de permitir que Keepalived asigne la VIP

REDIS_HOST="${1:-127.0.0.1}"
REDIS_PORT="${2:-6379}"
REDIS_PASSWORD_FILE="/etc/keepalived/redis.pass"

# Leer contraseña del archivo
if [ -f "$REDIS_PASSWORD_FILE" ]; then
    REDIS_PASSWORD=$(cat "$REDIS_PASSWORD_FILE" | tr -d '\n\r')
else
    exit 1
fi

# Verificar rol usando info replication
ROLE=$(redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning info replication 2>/dev/null | sed -n "2p" | tr -d '\r')

if [ "$ROLE" = "role:master" ]; then
    exit 0  # This node is master - should hold VIP
else
    exit 1  # This node is replica - should not hold VIP
fi
CHKEOF
    
    chmod +x /etc/keepalived/chk_redis.sh
    
    # Configuración adicional de SELinux (se hará al final después de iniciar Keepalived)
    setsebool -P httpd_can_network_connect 1 2>/dev/null || true
    
    # Verificar que el script funciona
    echo "Verificando script chk_redis..."
    if /etc/keepalived/chk_redis.sh 127.0.0.1 6379; then
        echo "Script chk_redis funciona correctamente (nodo es master)"
    else
        echo "Script chk_redis retornó error (nodo es replica, comportamiento esperado si no es master)"
    fi
    
    cat > /etc/keepalived/keepalived.conf <<EOF
global_defs {
    router_id REDIS_BACKUP_2
    enable_script_security
    script_user root
}

vrrp_script chk_redis {
    script "/etc/keepalived/chk_redis.sh 127.0.0.1 6379"
    interval 2
    weight -60
    fall 2
    rise 2
    timeout 5
    user root
}

vrrp_instance VI_1 {
    state BACKUP
    interface $NETWORK_INTERFACE
    virtual_router_id 51
    priority 70
    advert_int 1
    authentication {
        auth_type PASS
        auth_pass redis_keepalived
    }
    virtual_ipaddress {
        $VIP/24
    }
    track_script {
        chk_redis
    }
}
EOF
fi

# Configurar firewall
echo "Configurando firewall..."
if systemctl is-active --quiet firewalld; then
    firewall-cmd --permanent --add-port=6379/tcp
    firewall-cmd --permanent --add-port=26379/tcp
    # Permitir protocolo VRRP para Keepalived
    firewall-cmd --permanent --add-protocol=vrrp
    firewall-cmd --reload
    echo "✓ Firewall configurado (puertos Redis/Sentinel y protocolo VRRP)"
fi

# Configurar SELinux (si está activo)
if [ -f /usr/sbin/getenforce ] && [ "$(getenforce)" != "Disabled" ]; then
    setsebool -P httpd_can_network_connect 1
fi

# Validar configuración de Redis antes de iniciar
echo "Validando configuración de Redis..."
# Verificar sintaxis básica del archivo de configuración
if ! grep -q "^bind" /etc/redis/redis.conf; then
    echo "✗ ERROR: No se encontró directiva 'bind' en la configuración"
    exit 1
fi

if ! grep -q "^port" /etc/redis/redis.conf; then
    echo "✗ ERROR: No se encontró directiva 'port' en la configuración"
    exit 1
fi

echo "✓ Validación básica de configuración completada"

# Verificar que el archivo de configuración existe y es válido
if [ ! -f /etc/redis/redis.conf ]; then
    echo "ERROR: Archivo de configuración /etc/redis/redis.conf no existe"
    exit 1
fi

# Verificar permisos del directorio de datos
if [ ! -w /var/lib/redis ]; then
    echo "ADVERTENCIA: Directorio /var/lib/redis no tiene permisos de escritura"
    chmod 755 /var/lib/redis
    chown redis:redis /var/lib/redis 2>/dev/null || chown root:root /var/lib/redis
fi

# Iniciar y habilitar servicios
echo "Iniciando servicios..."
systemctl daemon-reload
systemctl enable redis

# Intentar iniciar Redis
if systemctl start redis; then
    echo "✓ Redis iniciado correctamente"
else
    echo "ERROR: Redis no pudo iniciar"
    echo "Revisando logs..."
    journalctl -u redis -n 20 --no-pager
    echo ""
    echo "Verificando configuración..."
    echo "Mostrando errores del log:"
    if [ -f /var/log/redis/redis.log ]; then
        tail -30 /var/log/redis/redis.log
    else
        echo "Log aún no existe, mostrando configuración problemática:"
        echo "Línea 35 y contexto:"
        sed -n '30,40p' /etc/redis/redis.conf
    fi
    echo ""
    echo "Por favor, revise los logs y la configuración"
    exit 1
fi

# Esperar a que Redis esté listo
sleep 3

# Verificar que Redis está funcionando
if redis-cli -h $NODE3_IP -p 6379 -a "$REDIS_PASSWORD" --no-auth-warning ping 2>/dev/null | grep -q PONG; then
    echo "✓ Redis está funcionando correctamente"
else
    echo "ERROR: Redis no está respondiendo"
    echo "Revisando logs..."
    tail -20 /var/log/redis/redis.log 2>/dev/null || journalctl -u redis -n 20 --no-pager
    exit 1
fi

# Verificar replicación
echo "Verificando replicación desde master..."
sleep 5
REPLICATION_STATUS=$(redis-cli -h $NODE3_IP -p 6379 -a "$REDIS_PASSWORD" --no-auth-warning INFO replication | grep "master_link_status" | cut -d: -f2 | tr -d '\r')
if [ "$REPLICATION_STATUS" = "up" ]; then
    echo "Replicación activa y funcionando"
else
    echo "ADVERTENCIA: Replicación no está activa aún. Puede tardar unos segundos."
fi

# Iniciar Sentinel
systemctl enable redis-sentinel
systemctl start redis-sentinel

# Iniciar Keepalived (si está configurado)
if [ -n "$VIP" ]; then
    systemctl enable keepalived
    systemctl start keepalived
    
    if systemctl is-active --quiet keepalived; then
        echo "✓ Keepalived iniciado correctamente"
    else
        echo "ERROR: Keepalived no pudo iniciar"
        journalctl -u keepalived -n 20 --no-pager
        exit 1
    fi
fi

# Configurar SELinux para Keepalived y Redis DESPUÉS de iniciar Keepalived
if [ -n "$VIP" ]; then
    echo "Configurando SELinux para Keepalived y Redis..."
    if [ -f /usr/sbin/getenforce ] && [ "$(getenforce)" != "Disabled" ]; then
        # Verificar que audit2allow esté disponible
        if ! command -v audit2allow >/dev/null 2>&1; then
            echo "Instalando policycoreutils-python-utils para audit2allow..."
            yum install -y policycoreutils-python-utils 2>/dev/null || true
        fi
        
        # Esperar a que Keepalived ejecute scripts y genere AVC
        echo "Esperando a que Keepalived ejecute scripts para generar AVC..."
        sleep 5
        
        # Ejecutar script varias veces para generar AVC
        echo "Ejecutando script de verificación para generar AVC..."
        for i in {1..5}; do
            /etc/keepalived/chk_redis.sh 127.0.0.1 6379 2>&1 >/dev/null || true
            sleep 1
        done
        
        # Esperar un poco más para que se registren los AVC
        sleep 2
        
        # Buscar AVC relacionados con redis-cli y keepalived
        AVC_OUTPUT=$(ausearch -m avc -ts recent 2>/dev/null | grep -E "(redis-cli|keepalived|redis_port_t)" || true)
        
        if [ -n "$AVC_OUTPUT" ]; then
            echo "AVC denegados encontrados, generando módulo de política SELinux..."
            MODULE_NAME="keepalived_redis"
            
            # Verificar si el módulo ya existe y eliminarlo antes de reinstalar
            if semodule -l 2>/dev/null | grep -q "^${MODULE_NAME}"; then
                echo "Módulo $MODULE_NAME ya existe, reinstalando..."
                semodule -r "$MODULE_NAME" 2>/dev/null || true
                sleep 1
            fi
            
            # Generar módulo usando audit2allow
            if ausearch -m avc -ts recent 2>/dev/null | grep -E "(redis-cli|keepalived|redis_port_t)" | audit2allow -M "$MODULE_NAME" 2>/dev/null; then
                if [ -f "${MODULE_NAME}.pp" ]; then
                    echo "Instalando módulo de política SELinux: $MODULE_NAME"
                    semodule -i "${MODULE_NAME}.pp" 2>/dev/null && {
                        echo "✓ Módulo SELinux $MODULE_NAME instalado correctamente"
                        rm -f "${MODULE_NAME}.te" "${MODULE_NAME}.mod" "${MODULE_NAME}.pp" 2>/dev/null || true
                        # Reiniciar Keepalived para aplicar cambios
                        echo "Reiniciando Keepalived para aplicar cambios de SELinux..."
                        systemctl restart keepalived
                        sleep 2
                    } || echo "ADVERTENCIA: No se pudo instalar el módulo SELinux automáticamente"
                fi
            else
                echo "ADVERTENCIA: No se pudo generar el módulo SELinux automáticamente"
            fi
        else
            echo "No se encontraron AVC denegados (puede que SELinux ya esté configurado o esté en modo permisivo)"
        fi
    fi
fi

# Mostrar estado
echo ""
echo "=========================================="
echo "Instalación completada - Nodo 3 (Replica)"
echo "=========================================="
echo "Estado de servicios:"
systemctl status redis --no-pager -l | head -5
echo ""
systemctl status redis-sentinel --no-pager -l | head -5
if [ -n "$VIP" ]; then
    echo ""
    systemctl status keepalived --no-pager -l | head -5
fi
echo ""
echo "Información de Redis:"
redis-cli -h $NODE3_IP -p 6379 -a "$REDIS_PASSWORD" --no-auth-warning INFO replication | grep -E "role|master_host|master_link_status|connected_slaves"
echo ""
echo "Información de Sentinel:"
redis-cli -h $NODE3_IP -p 26379 --no-auth-warning SENTINEL masters
echo ""

