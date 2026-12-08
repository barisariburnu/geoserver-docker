#!/bin/bash

# GeoServer Yönetim Script'i
# Bu script ile GeoServer'ı kolayca yönetebilirsiniz

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Renkli output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

print_info() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

read_compose_paths() {
    local settings mount
    settings=$(docker compose config --environment)
    DATA_ROOT=$(sed -n 's/^GEOSERVER_DATA_ROOT=//p' <<< "$settings")
    DATA_ROOT=$(realpath -m -- "${DATA_ROOT:-.}")
    SSL_DIR=$(sed -n 's/^NGINX_SSL_DIR=//p' <<< "$settings")
    SSL_DIR=$(realpath -m -- "${SSL_DIR:-./ssl}")
    mount=$(sed -n 's/^GEOSERVER_DATA_MOUNT=//p' <<< "$settings")

    if [[ -n $mount ]]; then
        mount=$(realpath -m -- "$mount")
        if ! mountpoint -q -- "$mount" || [[ $DATA_ROOT != "$mount" && $DATA_ROOT != "${mount%/}/"* ]]; then
            print_error "Veri yolu beklenen bağlı dosya sisteminde değil: $DATA_ROOT ($mount)"
            return 1
        fi
    fi
}

# Uygulamaya ait dizinleri kalıcı olarak etiketle. Özel TLS yollarını yöneticisi etiketler.
label_container_paths() {
    command -v getenforce >/dev/null && [[ $(getenforce) != Disabled ]] || return 0

    if ! command -v semanage >/dev/null || ! command -v restorecon >/dev/null; then
        print_error "SELinux için semanage ve restorecon kurun (RHEL tabanlı sistemlerde policycoreutils-python-utils)."
        return 1
    fi

    local path rule
    local -a administrator=() paths=("$DATA_ROOT"/{geoserver_data,postgres_data,gwc_cache,logs,geoserver_extensions,gdal_data} "$SCRIPT_DIR/nginx.conf")
    if (( EUID != 0 )); then administrator=(sudo); fi
    if [[ $SSL_DIR == "$SCRIPT_DIR/ssl" || $SSL_DIR == "$DATA_ROOT/ssl" ]]; then
        paths+=("$SSL_DIR")
    fi
    for path in "${paths[@]}"; do
        if [[ -L $path ]]; then
            print_error "SELinux etiketi için ayrılmış gerçek bir yol kullanın: $path"
            return 1
        fi
        rule=$(printf '%s' "$path" | sed 's/[][\\.^$*+?(){}|]/\\&/g')
        if [[ -d $path ]]; then rule+='(/.*)?'; fi
        "${administrator[@]}" semanage fcontext -a -t container_file_t "$rule"
        "${administrator[@]}" restorecon -R -- "$path"
    done
}

# Gerekli dizinleri oluştur
setup_directories() {
    read_compose_paths
    mkdir -p -- "$DATA_ROOT"/{geoserver_data,postgres_data,gwc_cache,logs,geoserver_extensions,gdal_data} "$SSL_DIR"
}

# GeoServer başlat
start_geoserver() {
    print_info "GeoServer başlatılıyor..."
    docker compose up -d --wait --wait-timeout 300 "$@"
    
    print_info "GeoServer başlatıldı. Loglara bakmak için: docker compose logs -f geoserver"
    print_info "GeoServer portu: $(docker compose port geoserver 8080)"
}

# GeoServer durdur
stop_geoserver() {
    print_info "GeoServer durduruluyor..."
    docker compose down
    print_info "GeoServer durduruldu!"
}

# GeoServer yeniden başlat
restart_geoserver() {
    print_info "GeoServer yeniden başlatılıyor..."
    docker compose restart
    docker compose up -d --wait --wait-timeout 300
    print_info "GeoServer yeniden başlatıldı!"
}

# Logları göster
show_logs() {
    docker compose logs -f geoserver
}

# GeoServer durumunu göster
status_geoserver() {
    docker compose ps
}

# Cache temizle
clear_cache() {
    print_info "Tile Layers > Seed/Truncate ile seçtiğiniz katmanın önbelleğini temizleyin."
    print_info "gwc_cache dizini gridset ve kota ayarlarını da içerir."
}

# Backup oluştur
backup_data() (
    set -e
    umask 077
    read_compose_paths
    local backup_dir="$DATA_ROOT/backups" staging archive postgis file
    local -a entries=(-C "$DATA_ROOT" geoserver_data)
    mkdir -p -- "$backup_dir"
    staging=$(mktemp -d "$backup_dir/.backup.XXXXXXXX")
    trap 'rm -f -- "$staging/postgis.dump" "$staging/archive.tar.gz"; rmdir -- "$staging"' EXIT
    archive="$backup_dir/geoserver_backup_$(date +%Y%m%d_%H%M%S)_${staging##*.}.tar.gz"

    postgis=$(docker compose --profile local-db ps --status running --quiet postgis)
    if [[ -n $postgis ]]; then
        docker exec "$postgis" sh -ec 'exec pg_dump --format=custom -U "$POSTGRES_USER" -d "$POSTGRES_DB"' > "$staging/postgis.dump"
        entries+=(-C "$staging" postgis.dump)
    elif [[ -s $DATA_ROOT/postgres_data/pgdata/PG_VERSION ]]; then
        print_warning "Yerel PostGIS duruyor. Mantıksal veritabanı yedeği için PostGIS'i başlatıp yeniden deneyin."
        return 1
    fi
    for file in gwc_cache/geowebcache.xml gwc_cache/geowebcache-diskquota.xml; do
        if [[ -f $DATA_ROOT/$file ]]; then entries+=(-C "$DATA_ROOT" "$file"); fi
    done
    tar --exclude=geoserver_data/gwc --exclude=geoserver_data/logs -czf "$staging/archive.tar.gz" "${entries[@]}"
    mv -- "$staging/archive.tar.gz" "$archive"
    print_info "Yedek oluşturuldu: $archive"
)

# Extension yükle
install_extension() {
    if [ -z "$1" ]; then
        print_error "Extension adı belirtilmedi!"
        print_info "Kullanım: $0 install-extension <extension_name>"
        exit 1
    fi
    
    print_info "Extension yükleniyor: $1"
    print_warning "Extension dosyalarını geoserver_extensions/ dizinine manuel olarak kopyalamanız gerekiyor."
    print_info "GeoServer'ı yeniden başlatmayı unutmayın: $0 restart"
}

# Sistem bilgilerini göster
show_info() {
    read_compose_paths
    print_info "GeoServer Sistem Bilgileri"
    echo "================================"
    echo "GeoServer Data Dizini: $DATA_ROOT/geoserver_data"
    echo "PostgreSQL Data Dizini: $DATA_ROOT/postgres_data"
    echo "GeoWebCache Dizini: $DATA_ROOT/gwc_cache"
    echo "Loglar: $DATA_ROOT/logs"
    echo "Extensions: $DATA_ROOT/geoserver_extensions"
    echo ""
    echo "Container Durumu:"
    docker compose ps
    echo ""
    echo "Disk Kullanımı:"
    du -sh -- "$DATA_ROOT"/{geoserver_data,postgres_data,gwc_cache} 2>/dev/null || echo "Henüz veri yok"
}

# Performans ayarlarını göster
show_performance_tips() {
    cat << 'EOF'
================================
GeoServer Performans İpuçları
================================

1. TIFF Optimizasyonu:
   - GeoTIFF dosyalarınızı cloud-optimized (COG) formatına dönüştürün
   - Komut: gdal_translate -co TILED=YES -co COMPRESS=LZW -co BIGTIFF=YES input.tif output_cog.tif

2. JVM Ayarları:
   - docker-compose.yml dosyasındaki INITIAL_MEMORY ve MAXIMUM_MEMORY değerlerini sisteminize göre ayarlayın
   - Önerilen: Toplam RAM'in %50-70'i

3. GeoWebCache:
   - Sık kullanılan katmanlar için tile cache oluşturun
   - Gridset'leri ihtiyacınıza göre optimize edin

4. Database İndeksleri:
   - PostGIS tablolarınızda spatial index oluşturun
   - VACUUM ve ANALYZE komutlarını düzenli çalıştırın

5. Nginx Cache:
   - WMS istekleri için cache süresini ayarlayın
   - Static dosyalar için uzun süreli cache kullanın

6. Monitoring:
   - GeoServer monitoring extension'ı yükleyin
   - Prometheus + Grafana ile metrikleri izleyin

7. Connection Pooling:
   - PostGIS connection pool ayarlarını optimize edin
   - Max connections: 50-100 arası

EOF
}

# Oracle kurulum bilgileri
show_oracle_setup() {
    cat << 'EOF'
================================
Oracle Desteği
================================

ojdbc17 taban imajdaki Oracle eklentisiyle gelir.
Dockerfile, orai18n kitaplığını Maven Central'dan indirir.

ADIM 1: Docker Image Oluşturma
-----------------------------------
  ./manage.sh rebuild

ADIM 2: GeoServer'ı Başlatma
-----------------------------------
  ./manage.sh start

ADIM 3: Doğrulama
-----------------------------------
  ./manage.sh verify-oracle

ADIM 4: Oracle Store Ekleme
-----------------------------------
  Web arayüzünden: Data → Stores → Add new Store → Oracle NG
  
  Bağlantı parametreleri:
    host:     Oracle sunucu adresi
    port:     1521
    database: SID veya Service Name
    schema:   Şema adı
    user:     Kullanıcı adı
    passwd:   Şifre

  orai18n sürümünü değiştirmek için Dockerfile'daki ORACLE_NLS_VERSION
  ayarını kullanın ve sürüm uyumluluğunu kontrol edin.

EOF
}

# Oracle kurulumunu doğrula
verify_oracle() {
    docker compose exec -T geoserver bash -ec '
        lib="$CATALINA_HOME/webapps/geoserver/WEB-INF/lib"
        for jar in ojdbc orai18n gt-jdbc-oracle; do
            if ! compgen -G "$lib/$jar*.jar" >/dev/null; then
                printf "Oracle kitaplığı eksik: %s\n" "$jar" >&2
                exit 1
            fi
        done
        printf "Oracle JDBC, i18n ve GeoServer Oracle eklentisi hazır.\n"
    '
}

# Docker image'ı yeniden oluştur
rebuild_image() {
    print_info "Docker image yeniden oluşturuluyor..."
    docker compose build geoserver
    print_info "Image başarıyla oluşturuldu!"
    print_info "Yeni imajı kullanmak için: ./manage.sh start"
}

# ECW kurulum talimatları
show_ecw_setup() {
    cat << 'EOF'
================================
ECW (ERDAS Compressed Wavelet) Desteği
================================

Proje imajı, GDAL ile GeoServer'da ECW v2 dosyalarını okumayı destekler.

1. GeoServer imajını yeniden derleyip dağıtın.
2. STABLE_EXTENSIONS içinde gdal-plugin bulunduğunu doğrulayın.
3. Konteynerde gdalinfo --format ECW ve gdalinfo /dosya/yolu/goruntu.ecw çalıştırın.
4. GeoServer'da Stores > Add new Store altında ECW'yi seçin.

SDK 3.3, ECW v3 dosyalarını açamaz. SDK lisansı ve kaynak adresi imajda
/usr/share/doc/libecwj2/ dizinindedir.

EOF
}

# Ana menü
show_menu() {
    cat << 'EOF'
================================
GeoServer Yönetim Script'i
================================
Komutlar:
  setup         - İlk kurulum (dizinleri hazırla ve SELinux etiketlerini uygula)
  start         - GeoServer'ı başlat
  stop          - GeoServer'ı durdur
  restart       - GeoServer'ı yeniden başlat
  logs          - Logları göster
  status        - Durum bilgisi
  clear-cache   - GeoWebCache temizleme talimatını göster
  backup        - Veri yedekle
  info          - Sistem bilgileri
  performance   - Performans ipuçları
  oracle        - Oracle kurulum talimatları
  verify-oracle - Oracle kurulumunu doğrula
  rebuild       - Docker image'ı yeniden oluştur
  ecw           - ECW kurulum talimatları
  
Kullanım: ./manage.sh [komut]
EOF
}

# Ana kontrol
case "${1:-}" in
    setup)
        setup_directories
        label_container_paths
        ;;
    start)
        setup_directories
        shift
        start_geoserver "$@"
        ;;
    stop)
        stop_geoserver
        ;;
    restart)
        restart_geoserver
        ;;
    logs)
        show_logs
        ;;
    status)
        status_geoserver
        ;;
    clear-cache)
        clear_cache
        ;;
    backup)
        backup_data
        ;;
    info)
        show_info
        ;;
    performance)
        show_performance_tips
        ;;
    oracle)
        show_oracle_setup
        ;;
    verify-oracle)
        verify_oracle
        ;;
    rebuild)
        rebuild_image
        ;;
    ecw)
        show_ecw_setup
        ;;
    *)
        show_menu
        exit 1
        ;;
esac
