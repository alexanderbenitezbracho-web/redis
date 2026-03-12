# Redis Sentinel Cluster con Keepalived

Scripts de instalación automática para cluster Redis con Sentinel y Keepalived en CentOS/RHEL.

## Estructura

- **Nodo 1**: Redis Master + Sentinel + Keepalived
- **Nodo 2**: Redis Replica + Sentinel + Keepalived
- **Nodo 3**: Redis Replica + Sentinel + Keepalived

## Instalación

### Nodo 1 (Master)
```bash
cd /opt/redis-sentinel
./install-node1-master.sh <IP_NODO1> <IP_NODO2> <IP_NODO3> [VIP]
```

### Nodo 2 (Replica)
```bash
cd /opt/redis-sentinel
./install-node2-replica.sh <IP_NODO1> <IP_NODO2> <IP_NODO3> [VIP]
```

### Nodo 3 (Replica)
```bash
cd /opt/redis-sentinel
./install-node3-replica.sh <IP_NODO1> <IP_NODO2> <IP_NODO3> [VIP]
```

**Ejemplo:**
```bash
./install-node1-master.sh 192.168.1.10 192.168.1.11 192.168.1.12 192.168.1.100
```

## Parámetros

- `<IP_NODO1>`: IP del nodo master
- `<IP_NODO2>`: IP del nodo replica 1
- `<IP_NODO3>`: IP del nodo replica 2
- `[VIP]`: IP Virtual para Keepalived (opcional)

## Configuración por Defecto

- Puerto Redis: 6379
- Puerto Sentinel: 26379
- Contraseña Redis: `D3f4ul7` (configurable con variable `REDIS_PASSWORD`)
- Contraseña Keepalived: `redis_keepalived`
- Quórum Sentinel: 2

### Personalizar Contraseña de Redis

Puedes cambiar la contraseña de Redis usando la variable de entorno `REDIS_PASSWORD`:

```bash
REDIS_PASSWORD="MiPassword123" ./install-node1-master.sh <IP_NODO1> <IP_NODO2> <IP_NODO3> [VIP]
```

**Importante:** Usa la misma contraseña en todos los nodos del cluster.

## Verificación Rápida

```bash
# Verificar Redis (usar la contraseña configurada, por defecto: D3f4ul7)
redis-cli -h <IP> -p 6379 -a D3f4ul7 --no-auth-warning ping

# Verificar rol
redis-cli -h <IP> -p 6379 -a D3f4ul7 --no-auth-warning role

# Verificar Sentinel
redis-cli -h <IP> -p 26379 SENTINEL get-master-addr-by-name mymaster

# Verificar VIP
ip addr show | grep 192.168.20.231
```

## Uso con VIP

```bash
# Conectar usando VIP (siempre apunta al master)
# Usar la contraseña configurada (por defecto: D3f4ul7)
redis-cli -h 192.168.20.231 -p 6379 -a D3f4ul7 --no-auth-warning

# Escribir datos
redis-cli -h 192.168.20.231 -p 6379 -a D3f4ul7 --no-auth-warning SET "test" "valor"

# Leer datos
redis-cli -h 192.168.20.231 -p 6379 -a D3f4ul7 --no-auth-warning GET "test"
```

## Gestión de Servicios

```bash
systemctl start|stop|restart|status redis
systemctl start|stop|restart|status redis-sentinel
systemctl start|stop|restart|status keepalived
```

## Prueba de Failover

1. Identificar master actual:
```bash
redis-cli -h <NODO> -p 26379 SENTINEL get-master-addr-by-name mymaster
```

2. Detener Redis en el master:
```bash
systemctl stop redis
```

3. Esperar 10-15 segundos y verificar nuevo master:
```bash
redis-cli -h <NODO> -p 26379 SENTINEL get-master-addr-by-name mymaster
```

4. Verificar que la VIP sigue funcionando:
```bash
# Usar la contraseña configurada (por defecto: D3f4ul7)
redis-cli -h <VIP> -p 6379 -a D3f4ul7 --no-auth-warning ping
```

## Archivos de Configuración

- Redis: `/etc/redis/redis.conf`
- Sentinel: `/etc/redis/sentinel.conf`
- Keepalived: `/etc/keepalived/keepalived.conf`
- Script verificación: `/etc/keepalived/chk_redis.sh`
- Contraseña Keepalived: `/etc/keepalived/redis.pass` (permisos 600, solo root)
- Script local: `/opt/redis-sentinel/chk_redis`
- Logs: `/var/log/redis/redis.log`, `/var/log/redis/sentinel.log`

## Troubleshooting

```bash
# Logs Redis
journalctl -u redis -f

# Logs Sentinel
journalctl -u redis-sentinel -f

# Logs Keepalived
journalctl -u keepalived -f

# Verificar firewall VRRP
firewall-cmd --list-protocols | grep vrrp
```

## Notas

- **Contraseña por defecto:** `D3f4ul7` - Cambiar en producción usando la variable `REDIS_PASSWORD`
- **Archivo redis.pass:** Se crea automáticamente en `/etc/keepalived/redis.pass` con permisos 600 para uso de Keepalived
- **Keepalived:** Usa el script `chk_redis.sh` que lee la contraseña desde `redis.pass` para verificar el rol de Redis
- **Firewall:** Se configura automáticamente (incluye VRRP)
- **SELinux:** Se configura automáticamente con audit2allow para permitir que Keepalived se conecte a Redis
- **VIP:** Se asigna automáticamente al nodo master mediante Keepalived con verificación de rol
- **Prioridades Keepalived:**
  - Nodo 1 (Master): priority 120, weight -60
  - Nodo 2 (Replica): priority 80, weight -60
  - Nodo 3 (Replica): priority 70, weight -60
