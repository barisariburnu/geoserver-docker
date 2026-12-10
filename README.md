# GeoServer Production Docker Kurulumu

Bu kurulum, yüksek performanslı, production-ready bir GeoServer ortamı sunar.

## 🚀 Özellikler

- **Optimize Edilmiş JVM**: G1GC, string deduplication, optimized heap
- **GeoWebCache**: Tile cache ile hızlı harita servisi
- **Nginx Reverse Proxy**: Cache, rate limiting, load balancing
- **PostgreSQL/PostGIS**: Coğrafi veri depolama
- **GDAL Desteği**: TIFF, ECW ve diğer formatlar
- **Host Erişimi**: Data klasörüne doğrudan erişim
- **Auto-restart**: Container çökmelerinde otomatik yeniden başlatma
- **Health Check**: Container sağlık kontrolü

## Gereksinimler ve kurulum

Repo, digest ile sabitlenmiş GeoServer 2.28.6 taban imajını kullanır. Docker Engine ve Docker Compose eklentisi gerekir. Linux/amd64 üzerinde Oracle ve ECW desteği doğrulanmıştır. Açılışta otomatik başlatma için Linux sunucuda systemd kullanılır.

[Hızlı başlangıç](QUICKSTART.md) mevcut `docker-compose.yml`, `.env.example`, `manage.sh` ve `geoserver.service` dosyalarıyla kurulumu anlatır. GeoServer, varsayılan yerel adresi `http://127.0.0.1:8080/geoserver` üzerinden erişime açılır. Yönetici parolasını `.env` içinde belirleyin.

`GEOSERVER_DATA_ROOT` kalıcı verilerin host üzerindeki köküdür. Ayrı bir dosya sistemi kullanıyorsanız `GEOSERVER_DATA_MOUNT` alanına bağlama noktasını yazın. Yönetim betiği dizinleri oluşturmadan önce bağlama noktasını denetler. Docker imajlarının konumunu Docker Engine yönetir.

[AI ajanı kurulum rehberi](AGENT_INSTALL.md), yeni bir sunucuda otomatik kurulum ve doğrulama adımlarını içerir.

## Dizinler

| Dosya veya dizin | İşlev |
|---|---|
| `docker-compose.yml`, `Dockerfile`, `manage.sh` | Uygulama, imaj ve yönetim komutları |
| `.env` | Ortama özel değerler ve parolalar |
| `${GEOSERVER_DATA_ROOT}/geoserver_data` | Katalog, stiller, güvenlik ayarları ve katalog içindeki rasterlar |
| `${GEOSERVER_DATA_ROOT}/gwc_cache` | Tile cache, gridset tanımları ve disk kotası |
| `${GEOSERVER_DATA_ROOT}/logs` | GeoServer uygulama logları |
| `${GEOSERVER_DATA_ROOT}/postgres_data` | `local-db` profilinde yerel PostGIS verisi |
| `${NGINX_SSL_DIR}` | Nginx HTTPS sertifika ve yönlendirme dosyaları |

## 🎯 Yönetim Komutları

```bash
# GeoServer'ı başlat
./manage.sh start

# GeoServer'ı durdur
./manage.sh stop

# Yeniden başlat
./manage.sh restart

# Logları görüntüle
./manage.sh logs

# Durum kontrolü
./manage.sh status

# Katman önbelleğini güvenli temizlemek için talimatlar
./manage.sh clear-cache

# Backup oluştur
./manage.sh backup

# Sistem bilgileri
./manage.sh info

# Performans ipuçları
./manage.sh performance
```

## 🔥 TIFF Optimizasyonu

Yüksek boyutlu TIFF dosyaları için:

### 1. Cloud-Optimized GeoTIFF (COG) Oluşturma

```bash
# GDAL ile COG oluşturma
gdal_translate -of GTiff \
  -co TILED=YES \
  -co COMPRESS=LZW \
  -co BIGTIFF=YES \
  -co BLOCKXSIZE=512 \
  -co BLOCKYSIZE=512 \
  input.tif output_cog.tif

# Overviews (piramit) oluşturma
gdaladdo -r average output_cog.tif 2 4 8 16 32 64
```

### 2. GeoServer'da TIFF Katmanı Eklerken

1. **Data** → **Stores** → **Add new Store** → **GeoTIFF**
2. **Connection Parameters**:
   - Use JAI ImageRead: `true`
   - Use Multithreading: `true`
   - Overview Policy: `QUALITY` veya `SPEED`
   - Max Allowed Tiles: `2147483647`

### 3. Coverage Ayarları

Layer yapılandırmasında:

- **Tile Cache**: Etkinleştirin
- **Tile Size**: 256x256 veya 512x512
- **Gridset**: İhtiyacınıza göre (EPSG:4326, EPSG:3857)

## 🗄️ PostgreSQL/PostGIS Kullanımı

### Bağlantı bilgileri

Mevcut bir PostGIS sunucusu kullanıyorsanız GeoServer Store ayarlarına sunucunun DNS adını, portunu, veritabanını ve bağlantı kullanıcı bilgilerini girin.

Compose içindeki yerel PostGIS için `.env` içinde `COMPOSE_PROFILES=local-db` ve `POSTGRES_PASSWORD` ayarlayın. GeoServer bağlantı adresi `postgis:5432` olur. Veritabanı ve kullanıcı adları `POSTGRES_DB` ve `POSTGRES_USER` alanlarından alınır.

### PostGIS Tablo Oluşturma Örneği

```sql
-- Spatial extension etkinleştir (zaten aktif)
CREATE EXTENSION IF NOT EXISTS postgis;

-- Örnek tablo
CREATE TABLE public.my_spatial_data (
    id SERIAL PRIMARY KEY,
    name VARCHAR(255),
    geom GEOMETRY(Point, 4326)
);

-- Spatial index
CREATE INDEX idx_my_spatial_data_geom
ON public.my_spatial_data
USING GIST(geom);

-- Örnek veri
INSERT INTO public.my_spatial_data (name, geom)
VALUES ('Ankara', ST_SetSRID(ST_MakePoint(32.8597, 39.9334), 4326));
```

## 🔌 Eklenti Kurulumu

### Varsayılan Olarak Yüklü Eklentiler

- Vector Tiles
- Charts
- CSS Styling
- MBStyle
- WPS (Web Processing Service)
- Importer
- GDAL/OGR

### Ek eklenti ve Oracle desteği

`STABLE_EXTENSIONS` ile etkin eklentileri belirleyin. GeoServer eklentilerinin imajdaki GeoServer sürümüyle eşleşmesi gerekir.

`ojdbc17` taban imajdaki Oracle eklentisiyle gelir. Dockerfile, `orai18n` kitaplığını Maven Central'dan indirir. İmajı yeniden derlemek gerekiyorsa:

```bash
./manage.sh rebuild
./manage.sh start
```

#### 2. Doğrulama

```bash
# Oracle kurulumunu doğrulayın
./manage.sh verify-oracle
```

#### 3. Oracle Store Ekleme

GeoServer web arayüzünden: **Data** → **Stores** → **Add new Store** → **Oracle NG**

Bağlantı parametreleri:

- **host**: Oracle sunucu adresi
- **port**: 1521
- **database**: SID veya Service Name
- **schema**: Şema adı
- **user**: Kullanıcı adı
- **passwd**: Şifre
- **Expose primary keys**: true (önerilir)

Connection pool ayarları:

- **min connections**: 5
- **max connections**: 20
- **validate connections**: true
- **Test while idle**: true

## ⚙️ Performans Optimizasyonu

### 1. JVM Ayarları

`docker-compose.yml` içinde:

```yaml
environment:
  INITIAL_MEMORY: "4G" # Başlangıç heap (RAM'in %25-30'u)
  MAXIMUM_MEMORY: "8G" # Maksimum heap (RAM'in %50-70'i)
```

### 2. GeoServer Global Ayarları

Web arayüzünden: **Settings** → **Global**

- **Number of decimals**: 6
- **Character Set**: UTF-8
- **Proxy Base URL**: https://maps.example.org/geoserver
- **Logging Profile**: PRODUCTION_LOGGING.xml
- **Enable Global Services**: Sadece gerekli servisleri aktifleştirin

### 3. WMS Ayarları

**Settings** → **WMS**:

- **Max rendering memory (KB)**: 524288 (512 MB)
- **Max rendering time (s)**: 60
- **Max rendering errors**: 1000

### 4. Coverage Access Ayarları

**Settings** → **Coverage Access**:

- **Core Pool Size**: 4
- **Max Pool Size**: 8
- **Queue Type**: UNBOUNDED
- **ImageIO Cache Memory Threshold**: 0.75

### 5. GeoWebCache Ayarları

```bash
# GeoWebCache arayüzü
http://sunucu-ip:8080/geoserver/gwc/

# Disk quota ayarlama
# Settings → Tile Caching → Disk Quota
# Disk quota enabled: true
# Maximum disk quota: 10 GB
```

### 6. Database Connection Pool

GeoServer'da PostGIS store oluştururken:

- **min connections**: 5
- **max connections**: 50
- **validate connections**: true
- **Test while idle**: true
- **Max wait**: 10 seconds

## 📊 Monitoring

### GeoServer Metrics

```bash
# JVM metrikleri
curl http://localhost:8080/geoserver/rest/about/system-status.json

# Container metrikleri
docker stats geoserver
```

### Log Görüntüleme

```bash
# Tüm loglar
./manage.sh logs

# Sadece GeoServer
docker logs -f geoserver

# Host üzerinden
tail -f logs/geoserver.log
```

## Güvenlik

- Parolaları `.env` içinde, sertifika ve özel anahtarları Nginx’e ayırdığınız dizinde saklayın. Bu dosyaların erişimini kısıtlayın.
- GeoServer doğrudan portunu yerel adreste bırakın. Nginx HTTPS ayarı ve alan adı için [hızlı başlangıcı](QUICKSTART.md#https-ve-sunucu-açılışı) izleyin.
- GeoServer imajını güncellerken kullanımda olan eklentilerle örnek katman isteklerini test edin. [GeoServer güvenlik duyuruları](https://geoserver.org/blog/)

## 🔄 Backup ve Restore

GeoServer kataloğuna yazan işleri duraklatın. Yerel PostGIS kullanıyorsanız tutarlı bir mantıksal yedek alınabilmesi için veritabanı çalışır durumda kalsın.

```bash
./manage.sh backup
```

Arşiv, veri kökündeki `backups/` dizinine yazılır. Kataloğu, mevcut GeoWebCache gridset ve kota XML dosyalarını ve varsa yerel PostGIS’in `pg_dump` çıktısını içerir. Harici veritabanlarını kendi yedekleme yöntemleriyle, TLS dosyalarını ve katalog dışında bağlı rasterları ayrı olarak yedekleyin. Arşivi sunucu dışında da saklayın.

Geri yüklemeyi test ortamında prova edin. Arşiv içeriğini `tar -tzf` ile inceleyin ve ayrı bir hazırlık dizinine çıkarın. Hedef GeoServer’ı durdurun, katalog ve GeoWebCache yapılandırmasını ilgili host dizinlerine yerleştirin ve `./manage.sh setup` ile etiketleri denetleyin. Yerel veritabanı yedeği varsa boş hedef veritabanına `pg_restore` ile geri yükleyin. `./manage.sh start` sonrasında örnek harita ve veri isteklerini kontrol edin.

## 📝 WMS/WFS Örnek İstekler

### GetCapabilities

```
http://localhost:8080/geoserver/wms?service=WMS&version=1.3.0&request=GetCapabilities
```

### GetMap

```
http://localhost:8080/geoserver/wms?
  service=WMS&
  version=1.3.0&
  request=GetMap&
  layers=workspace:layer&
  styles=&
  bbox=minx,miny,maxx,maxy&
  width=768&
  height=512&
  srs=EPSG:4326&
  format=image/png
```

### WFS GetFeature

```
http://localhost:8080/geoserver/wfs?
  service=WFS&
  version=2.0.0&
  request=GetFeature&
  typeName=workspace:layer&
  outputFormat=application/json
```

## 🐛 Sorun Giderme

### Container Başlamıyor

```bash
# Logları kontrol edin
docker logs geoserver

# Port çakışması kontrolü
sudo netstat -tulpn | grep :8080

# Disk alanı kontrolü
df -h
```

### Yavaş Performans

1. JVM memory ayarlarını kontrol edin
2. GeoWebCache cache boyutunu artırın
3. Coverage thread pool ayarlarını optimize edin
4. TIFF dosyalarını COG formatına çevirin
5. Database indekslerini kontrol edin

### TIFF Açılmıyor

1. GDAL kurulumunu kontrol edin
2. JAI ayarlarını kontrol edin
3. TIFF formatını doğrulayın (COG olmalı)
4. Coverage store ayarlarını kontrol edin

## 📚 Kaynaklar

- [GeoServer Documentation](https://docs.geoserver.org/)
- [GeoTools Documentation](https://docs.geotools.org/)
- [PostGIS Documentation](https://postgis.net/documentation/)
- [GDAL Documentation](https://gdal.org/)

## 🤝 Destek

Sorun yaşarsanız:

1. Logları kontrol edin: `./manage.sh logs`
2. Sistem bilgilerini görüntüleyin: `./manage.sh info`
3. GeoServer community forumlarına başvurun

## 📄 Lisans

Bu kurulum scripti MIT lisansı altındadır.
GeoServer ve ilgili bileşenler kendi lisanslarına tabidir.
