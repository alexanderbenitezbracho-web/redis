#!/bin/bash
# Script de verificación de Redis mediante VIP
# Verifica el funcionamiento de Redis a través de la IP Virtual 192.168.20.231

VIP="192.168.20.231"
REDIS_PORT="6379"
REDIS_PASSWORD="redis123"
REDIS_CLI="/usr/bin/redis-cli"
TIMEOUT=5

# Colores para output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Contador de pruebas
TESTS_PASSED=0
TESTS_FAILED=0

# Función para imprimir resultados
print_result() {
    local status=$1
    local message=$2
    if [ "$status" -eq 0 ]; then
        echo -e "${GREEN}✓${NC} $message"
        ((TESTS_PASSED++))
    else
        echo -e "${RED}✗${NC} $message"
        ((TESTS_FAILED++))
    fi
}

print_info() {
    echo -e "${BLUE}ℹ${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
}

# Encabezado
echo "=========================================="
echo "Verificación de Redis mediante VIP"
echo "=========================================="
echo "VIP: $VIP"
echo "Puerto: $REDIS_PORT"
echo "Fecha: $(date)"
echo "=========================================="
echo ""

# Verificar que redis-cli está disponible
if [ ! -f "$REDIS_CLI" ]; then
    print_warning "redis-cli no encontrado en $REDIS_CLI, buscando en PATH..."
    if ! command -v redis-cli >/dev/null 2>&1; then
        echo -e "${RED}ERROR: redis-cli no está instalado${NC}"
        exit 1
    else
        REDIS_CLI="redis-cli"
    fi
fi

# Test 1: Verificar conectividad básica (PING)
print_info "Test 1: Verificando conectividad básica (PING)..."
PING_RESULT=$(timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning ping 2>/dev/null)
if [ "$PING_RESULT" = "PONG" ]; then
    print_result 0 "Redis responde correctamente a través de la VIP"
else
    print_result 1 "Redis NO responde a través de la VIP"
    echo -e "${RED}Error: No se pudo conectar a Redis en $VIP:$REDIS_PORT${NC}"
    echo ""
    echo "Posibles causas:"
    echo "  - La VIP no está asignada a ningún nodo"
    echo "  - Redis no está ejecutándose en el nodo master"
    echo "  - Problemas de red o firewall"
    echo "  - Contraseña incorrecta"
    exit 1
fi
echo ""

# Test 2: Verificar rol del servidor
print_info "Test 2: Verificando rol del servidor..."
ROLE=$(timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning role 2>/dev/null | head -1)
if [ -n "$ROLE" ]; then
    if [ "$ROLE" = "master" ]; then
        print_result 0 "El servidor es MASTER (correcto para VIP)"
    else
        print_warning "El servidor es $ROLE (debería ser master para VIP)"
    fi
    echo "  Rol: $ROLE"
else
    print_result 1 "No se pudo obtener el rol del servidor"
fi
echo ""

# Test 3: Operación de escritura (SET)
print_info "Test 3: Probando operación de escritura (SET)..."
TEST_KEY="redis_vip_test_$(date +%s)"
TEST_VALUE="test_value_$(date +%s)"
SET_RESULT=$(timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning SET "$TEST_KEY" "$TEST_VALUE" 2>/dev/null)
if [ "$SET_RESULT" = "OK" ]; then
    print_result 0 "Escritura (SET) exitosa"
else
    print_result 1 "Escritura (SET) falló: $SET_RESULT"
fi
echo ""

# Test 4: Operación de lectura (GET)
print_info "Test 4: Probando operación de lectura (GET)..."
GET_RESULT=$(timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning GET "$TEST_KEY" 2>/dev/null)
if [ "$GET_RESULT" = "$TEST_VALUE" ]; then
    print_result 0 "Lectura (GET) exitosa - Valor correcto"
else
    print_result 1 "Lectura (GET) falló o valor incorrecto"
    echo "  Esperado: $TEST_VALUE"
    echo "  Obtenido: $GET_RESULT"
fi
echo ""

# Limpiar clave de prueba
timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning DEL "$TEST_KEY" >/dev/null 2>&1

# Test 5: Información de replicación
print_info "Test 5: Información de replicación..."
REPLICATION_INFO=$(timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning INFO replication 2>/dev/null)
if [ -n "$REPLICATION_INFO" ]; then
    print_result 0 "Información de replicación obtenida"
    echo "  Detalles:"
    echo "$REPLICATION_INFO" | grep -E "role:|master_host:|master_link_status:|connected_slaves:|master_repl_offset:" | sed 's/^/    /'
else
    print_result 1 "No se pudo obtener información de replicación"
fi
echo ""

# Test 6: Información del servidor
print_info "Test 6: Información del servidor..."
SERVER_INFO=$(timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning INFO server 2>/dev/null)
if [ -n "$SERVER_INFO" ]; then
    print_result 0 "Información del servidor obtenida"
    REDIS_VERSION=$(echo "$SERVER_INFO" | grep "redis_version:" | cut -d: -f2 | tr -d '\r')
    UPTIME=$(echo "$SERVER_INFO" | grep "uptime_in_seconds:" | cut -d: -f2 | tr -d '\r')
    echo "  Versión Redis: $REDIS_VERSION"
    echo "  Uptime: $UPTIME segundos"
else
    print_result 1 "No se pudo obtener información del servidor"
fi
echo ""

# Test 7: Estadísticas de memoria
print_info "Test 7: Estadísticas de memoria..."
MEMORY_INFO=$(timeout $TIMEOUT $REDIS_CLI -h "$VIP" -p "$REDIS_PORT" -a "$REDIS_PASSWORD" --no-auth-warning INFO memory 2>/dev/null)
if [ -n "$MEMORY_INFO" ]; then
    print_result 0 "Información de memoria obtenida"
    USED_MEMORY=$(echo "$MEMORY_INFO" | grep "used_memory_human:" | cut -d: -f2 | tr -d '\r')
    MAX_MEMORY=$(echo "$MEMORY_INFO" | grep "maxmemory_human:" | cut -d: -f2 | tr -d '\r')
    echo "  Memoria usada: $USED_MEMORY"
    if [ -n "$MAX_MEMORY" ] && [ "$MAX_MEMORY" != "0B" ]; then
        echo "  Memoria máxima: $MAX_MEMORY"
    fi
else
    print_result 1 "No se pudo obtener información de memoria"
fi
echo ""

# Test 8: Verificar que la VIP está activa en algún nodo
print_info "Test 8: Verificando disponibilidad de la VIP en la red..."
if ping -c 1 -W 2 "$VIP" >/dev/null 2>&1; then
    print_result 0 "La VIP responde a ping"
else
    print_warning "La VIP no responde a ping (puede ser normal si ICMP está bloqueado)"
fi
echo ""

# Resumen final
echo "=========================================="
echo "Resumen de pruebas"
echo "=========================================="
echo -e "Pruebas exitosas: ${GREEN}$TESTS_PASSED${NC}"
echo -e "Pruebas fallidas: ${RED}$TESTS_FAILED${NC}"
echo ""

if [ $TESTS_FAILED -eq 0 ]; then
    echo -e "${GREEN}✓ Todas las pruebas pasaron correctamente${NC}"
    echo -e "${GREEN}Redis está funcionando correctamente a través de la VIP $VIP${NC}"
    exit 0
else
    echo -e "${YELLOW}⚠ Algunas pruebas fallaron${NC}"
    echo -e "${YELLOW}Revisar la configuración de Redis y Keepalived${NC}"
    exit 1
fi