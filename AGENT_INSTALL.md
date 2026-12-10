# GeoServer AI ajanı kurulum rehberi

Bu dosya bir uygulama talimatıdır. GeoServer'ı yetkilendirilen Linux sunucuda bu reponun Docker Compose tanımıyla sıfırdan kur. Komutları sırayla çalıştır, çıktıları kontrol et ve ilk hata sonrası sebebi araştır. İşlem sonunda doğrulayabildiğin sonuçları bildir. Başka bir uygulama deposuna veya kurulumuna ihtiyaç yoktur.

## 1. Hedefi ve girdileri belirle

| Girdi | Karar |
| --- | --- |
| Hedef sunucu ve erişim | Kullanıcının belirttiği Linux sunucuyu ve SSH hesabını kullan. Komutlara başlamadan önce `hostname`, `id` ve `uname -m` ile doğru oturumu doğrula. İlk SSH bağlantısında host anahtarını güvenilir bir kanaldan doğrula. |
| Kaynak sürümü | Kullanıcı sürüm verdiyse onu kullan. Aksi halde deponun `main` dalındaki commit'i al ve kurulum raporuna yaz. |
| Kurulum dizini | Kullanıcının verdiği boş dizini kullan. Konum belirtilmediyse erişebildiğin yeni bir dizin seç. Göreli veri yolları bu checkout'a göre çözülür. |
| Kalıcı veri | `GEOSERVER_DATA_ROOT` için boş ve yazılabilir bir mutlak yol seç. Varsayılan olarak checkout içindeki veri dizinlerini kullanabilirsin. Özel bir disk istendiyse gerçek bağlama noktasını `GEOSERVER_DATA_MOUNT` olarak ayarla ve `findmnt` ile doğrula. |
| Veritabanı | Yerel PostGIS istendiyse `local-db` profilini aç. Harici veritabanı kullanılıyorsa bağlantı ve şema bilgilerini özel kanaldan edin. GeoServer'ı açmak için veritabanı gerekmez. |
| Erişim | Varsayılan olarak GeoServer ve Nginx'i loopback adresinde tut. Ağ erişimi isteniyorsa alan adı, port, bağlanılacak IP ve TLS zinciri ve anahtarının yerel yollarını doğrula. |

Geçerli hedef veya yetki eksikse yalnızca eksik bilgiyi iste. Mevcut `geoserver`, `geoserver-nginx` ve etkinleştirilecekse `postgis` konteynerlerini ve portlarını kontrol et. Hedefteki mevcut bir kurulum veya veri dizini başka bir işleme aittir. Ayrı ve boş bir hedef seç ya da kullanıcıya durumu bildir. Aynı işlemi sürdürüyorsan kendi oluşturduğun `.env`, dizinleri ve konteynerleri yeniden kullan. Açılmış servisleri ve veri dizinlerini başka bir çalıştırmanın parçası olarak silme.

## 2. Docker ve depoyu hazırla

1. `cat /etc/os-release`, `df -h`, `free -h`, `docker info` ve `docker compose version` ile platformu kontrol et. Oracle ve ECW içeren imaj için doğrulanmış mimari Linux/amd64'tür. Docker Engine veya Compose eksikse dağıtımın resmi kurulum adımlarını uygula. Kullanıcıdan gereken yönetici erişimi yoksa yapılan ve kalan adımları bildir. [Docker Engine](https://docs.docker.com/engine/install/) · [Docker Compose](https://docs.docker.com/compose/install/)
2. Yeni kurulum dizinine bu repoyu klonla. Dizin zaten bu kuruluma aitse mevcut checkout'un uzak adresini, dalını ve değişikliklerini kontrol et. Belirtilmişse istenen ref'e geç.

   ```bash
   git clone https://github.com/barisariburnu/geoserver-docker.git
   cd geoserver-docker
   git rev-parse HEAD
   ```

3. `umask 077` ile çalış. `.env` ilk kez hazırlanıyorsa `cp .env.example .env` ve `chmod 600 .env` çalıştır. Aşağıdaki değerleri yerel dosyada güncelle. Parolaları `openssl rand -hex 32` ile ayrı ayrı üretip doğrudan korumalı dosyaya yaz. Parolaları komut argümanına, çıktı akışına veya repoya koyma. Ayar dosyasını shell betiği olarak çalıştırma.

   - `GEOSERVER_ADMIN_USER` ve `GEOSERVER_ADMIN_PASSWORD`.
   - `GEOSERVER_DATA_ROOT` ve varsa `GEOSERVER_DATA_MOUNT`. Mutlak veri kökü gerekiyorsa yetkili olduğun yerde oluştur.
   - `INITIAL_MEMORY` ve `MAXIMUM_MEMORY`. İlk değer üst sınırı aşmasın. Üst sınır Docker, işletim sistemi ve diğer servisler için RAM bıraksın.
   - Yerel PostGIS seçildiyse `COMPOSE_PROFILES=local-db`, `POSTGRES_DB`, `POSTGRES_USER` ve ayrı bir `POSTGRES_PASSWORD`. Veritabanı host portu açılmaz. GeoServer içinden adres `postgis:5432` olur.
   - `GEOSERVER_PORT`, `NGINX_HTTP_PORT` ve `NGINX_HTTPS_PORT`. `ss -ltn` ve Compose ile beklenen dinleyicilerin boş olduğundan emin ol. Loopback testi için çakışan port yerine uygun bir port seç ve bunu raporla.

4. SELinux etkinse uygulama yollarını etiketlemek için gereken araçları dağıtım paketlerinden kur. RHEL ailesinde `policycoreutils-python-utils` kullanılır. `manage.sh setup` ayrı veri köküyle gönderilen bağlama noktasını doğrular. Özel bir TLS dizini kullanılıyorsa yalnızca bu uygulamaya ayrılan dizinin kapsayıcı tarafından okunabilir etiketini doğrula.

## 3. Hazırla ve başlat

İlk kurulumda aşağıdaki komutları repo içinde çalıştır. Her komutun bitmesini ve çıkış durumunu kontrol et. `setup` yarıda kesildiyse tekrar çalıştırmadan önce hata çıktısını ve mevcut dizinleri kontrol et. SELinux kuralı zaten varsa aynı kuralı yeniden eklemek yerine ilgili dizinin etiketini doğrula.

```bash
docker compose config --quiet
bash manage.sh setup
bash manage.sh start --build
docker compose ps
```

Derleme, digest ile sabitlenmiş GeoServer taban imajını kullanır ve Oracle ile GDAL ECW bileşenlerini hazırlar. Ağ veya kaynak indirme hatasında derleme çıktısını incele. Kullanıcı önceden doğrulanmış bir registry imajı verdiyse `GEOSERVER_IMAGE` değerini ayarla, `docker compose pull geoserver` ile imajı al ve `bash manage.sh start --no-build` ile başlat. Derleme veya sağlık kontrolü başarısızsa ilk neden için `docker compose logs --tail 100 geoserver nginx` kullan.

### HTTPS istendiğinde

Bu reponun Nginx’i `NGINX_SSL_DIR/ingress/*.conf` dosyalarını yükler. Yetkilendirilen sertifika zinciri ve özel anahtarı bu uygulamanın TLS dizinine yerleştir. [Hızlı başlangıçtaki TLS sunucu bloğu](QUICKSTART.md#https-ve-sunucu-açılışı) ile `/geoserver/` yolunu `http://geoserver:8080` hedefine yönlendir. Gerçek hostname ve gerekiyorsa standart dışı dış portu kullanarak `GEOSERVER_JAVA_OPTIONS=-DPROXY_BASE_URL=<https-url>/geoserver` ve `GEOSERVER_CSRF_WHITELIST` ayarlarını doldur. Dosya güvenliğini ve sertifikanın alan adını doğrula.

Önce loopback üzerinde `docker compose exec -T nginx nginx -t` çalıştır, ardından yapılandırmayı yeniden yükle ve doğrulanmış CA ile HTTPS isteği yap. Sertifika zincirine güvenilmiyorsa doğrulamayı kapatma. HTTPS doğrulandıktan sonra istenen IP'yi `NGINX_BIND_ADDRESS` olarak ayarla, gerekirse `NGINX_HTTP_BIND_ADDRESS` değerini de ayrı belirle ve Compose'u tekrar uygula. DNS veya güvenlik duvarı değişikliği yalnızca yetkilendirilen adrese ve porta uygulanır. Açılışta ayrı bir disk gerekiyorsa Docker servisini o bağlama noktasına bağımlı yap. Repo `/opt/geoserver` yoluna kurulmuşsa [systemd birimi](geoserver.service) de kullanılabilir.

## 4. Doğrula ve raporla

1. `docker compose ps` çıktısında GeoServer'ın sağlıklı ve istenen diğer servislerin çalışır durumda olduğunu doğrula. `docker inspect` ile GeoServer'ın `/opt/geoserver/data_dir` hedefinin beklenen kalıcı host dizinine bağlı olduğunu kontrol et. Gelecekte dosya yüklemeye ayrılacak klasör bunun içindeki `uploads` alt dizinidir.
2. Seçilen HTTP portunu `GEOSERVER_PORT` olarak komut ortamına aktar. HTTPS istenmişse aşağıdaki WMS sınamasını ayrıca gerçek HTTPS adresinde, sertifika doğrulaması açıkken tekrarla.

   ```bash
   base="http://127.0.0.1:${GEOSERVER_PORT:-8080}/geoserver"
   curl --noproxy '*' -fsS -o /dev/null "$base/web/"
   curl --noproxy '*' -fsS "$base/ows?service=WMS&version=1.3.0&request=GetCapabilities" |
     python3 -c 'import sys, xml.etree.ElementTree as E; assert E.parse(sys.stdin).getroot().tag.split("}")[-1] == "WMS_Capabilities"'
   bash manage.sh verify-oracle
   docker compose exec -T geoserver gdalinfo --format ECW
   ```

3. Ayrılmış GeoServer yönetici hesabıyla arayüzden giriş yap veya `/geoserver/rest/about/version.json` için doğrulanmış HTTP Basic Auth kullan. Parolayı korumalı yerel kaynaktan al. Oracle kontrolü kitaplıkları doğrular. Gerçek Oracle veya harici PostGIS bağlantısını ancak erişim verilmişse ayrı bir sorguyla doğrula.
4. Yerel PostGIS profili açıksa aşağıdaki sorgu sürüm döndürmeli.

   ```bash
   docker compose --profile local-db exec -T postgis sh -ec      'psql -X -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Atc "SELECT PostGIS_Version()"'
   ```

5. Hedef sunucu, kaynak commit, kurulum dizini, veri kökü, hizmet adresi ve doğrulama çıktılarını özetle. HTTPS, Oracle veri kaynağı veya PostGIS gibi uygulanmayan seçenekleri kurulu olarak raporlama. Parolaları rapora ekleme.
