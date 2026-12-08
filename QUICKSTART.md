# GeoServer Hızlı Başlangıç

Linux üzerinde Docker Engine ve Docker Compose eklentisini kurun. Komutlarda `docker compose` kullanılır. [Docker kurulum kılavuzu](https://docs.docker.com/engine/install/)

## 1. Mevcut Compose projesini hazırlayın

```bash
git clone https://github.com/barisariburnu/geoserver-docker.git
cd geoserver-docker
umask 077
cp -n .env.example .env
```

`.env` içinde `GEOSERVER_ADMIN_PASSWORD` alanına güçlü, benzersiz bir parola girin. Veri dosyalarını ayrı birime koyacaksanız önce birimi bağlayın, sonra `.env` içinde bu iki değeri girin. Aşağıdaki yollar örnektir.

```dotenv
GEOSERVER_DATA_MOUNT=/srv
GEOSERVER_DATA_ROOT=/srv/geoserver
```

Harici bir PostGIS kullanıyorsanız `COMPOSE_PROFILES` alanını boş bırakın. Yerel PostGIS için `COMPOSE_PROFILES=local-db` ayarlayın ve `POSTGRES_PASSWORD` girin. Yerel veritabanına GeoServer içinden `postgis:5432` ile bağlanılır.

## 2. Başlatın ve doğrulayın

```bash
./manage.sh setup
./manage.sh start
./manage.sh verify-oracle
docker compose exec -T geoserver gdalinfo --format ECW
```

`setup` veri yollarını hazırlar. SELinux kullanılıyorsa uygulama dizinlerini etiketler ve gerekirse `sudo` ister. Rocky Linux üzerinde `semanage` için `policycoreutils-python-utils` paketini yükleyin. Harici `NGINX_SSL_DIR` kullanılıyorsa yalnızca Nginx’e ayırdığınız dizini etiketleyin. SELinux `Enforcing` modunda kalabilir.

`start` sağlık kontrolünü bekler. İlk imaj derlemesi, ECW ve GDAL kaynaklarını indirdiği için daha uzun sürebilir. Kendi registry’nizde önceden doğruladığınız bir imaj varsa `.env` içinde `GEOSERVER_IMAGE` tanımlayın, `docker compose pull geoserver` çalıştırın ve `./manage.sh start --no-build` kullanın.

GeoServer arayüzü varsayılan ayarlarla `http://127.0.0.1:8080/geoserver` adresinde açılır. Kullanıcı adı ve parola `.env` dosyasından alınır. Basit servis testi için aşağıdaki komut WMS yeteneklerini XML olarak döndürür:

```bash
curl -fsS 'http://127.0.0.1:8080/geoserver/ows?service=WMS&version=1.3.0&request=GetCapabilities'
```

## HTTPS ve sunucu açılışı

Mevcut Nginx yapılandırması `NGINX_SSL_DIR` altındaki `ingress/*.conf` dosyalarını yükler. HTTPS sanal sunucusunu burada tanımlayın. Sertifika zincirini ve özel anahtarı erişimi kısıtlı bu alana yerleştirin. Örnek bir `ingress/geoserver.conf` dosyası:

```nginx
server {
    listen 443 ssl;
    server_name maps.example.org;
    ssl_certificate /etc/nginx/ssl/fullchain.pem;
    ssl_certificate_key /etc/nginx/ssl/privkey.pem;

    location /geoserver/ {
        proxy_pass http://geoserver:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $remote_addr;
    }
}
```

`.env` içinde `GEOSERVER_JAVA_OPTIONS=-DPROXY_BASE_URL=https://maps.example.org/geoserver` ve `GEOSERVER_CSRF_WHITELIST=maps.example.org` değerlerini kendi alan adınızla düzenleyin. GeoServer’ın doğrudan portunu yerel adreste tutun. HTTPS kontrolünden sonra `NGINX_BIND_ADDRESS` ile Nginx’in istemcilere hizmet vereceği IP’yi seçin. HTTP erişimi de gerekiyorsa `NGINX_HTTP_BIND_ADDRESS` değerini ayrıca ayarlayın.

```bash
./manage.sh start --no-build
docker compose exec -T nginx nginx -t
docker compose exec -T nginx nginx -s reload
```

Repo `/opt/geoserver` altında ve imajlar hazırsa, mevcut `geoserver.service` dosyasını kullanarak açılışta başlatabilirsiniz:

```bash
sudo install -m 0644 geoserver.service /etc/systemd/system/geoserver.service
sudo systemctl daemon-reload
sudo systemctl enable --now geoserver.service
```

Docker’ın yeniden başlatma ilkesi ile ayrı veri birimi kullanıyorsanız, Docker servisinin o birime bağımlılığını bir systemd drop-in dosyasında `RequiresMountsFor=/srv` ile tanımlayın. `/srv` yerine gerçek bağlama noktanızı yazın.

Geçiş yapıyorsanız eski kataloğu, rasterları ve GeoWebCache gridset/kota XML dosyalarını taşıyın. DNS veya istemci erişimini değiştirmeden önce HTTPS, WMS, WFS ve WMTS’yi, örnek bir raster haritasını ve kullanılan Oracle/PostGIS katmanlarından gerçek birer sorguyu doğrulayın. [Yedek ve geri yükleme](README.md#-backup-ve-restore)
