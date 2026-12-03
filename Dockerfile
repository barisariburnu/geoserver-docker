# syntax=docker/dockerfile:1
ARG GEOSERVER_BASE=kartoza/geoserver:2.28.2@sha256:2392747e3c3477836d10b2cb806577b8a62612a58244fbc7d11ed45cdd9ce27c
ARG GDAL_VERSION=3.8.4

FROM ${GEOSERVER_BASE} AS ecw-builder
ARG ECW_SOURCE_URL=https://downloads.sourceforge.net/project/libecw-legacy/libecwj2-3.3-2006-09-06.zip
ARG ECW_SOURCE_SHA256=60ae34e2ba34ca77525950822f53243f374940f1cd13d2460eabbbd759e11074
ARG GDAL_VERSION

RUN apt-get update && apt-get install -y --no-install-recommends \
        autoconf automake build-essential cmake libproj-dev libtool ninja-build \
    && rm -rf /var/lib/apt/lists/*

RUN <<'EOF'
set -eu
curl -fsSL --retry 3 "$ECW_SOURCE_URL" -o /tmp/libecwj2.zip
printf '%s  /tmp/libecwj2.zip\n' "$ECW_SOURCE_SHA256" | sha256sum -c -
unzip -q /tmp/libecwj2.zip -d /tmp
cd /tmp/libecwj2-3.3
sed -i '1i AUTOMAKE_OPTIONS = foreign' Makefile.am
sed -i 's/\r$//' Source/C/NCSEcw/lcms/missing
# The Unicode build cannot format a wide suffix and narrow HOME with the same specifier.
sed -i 's@sUserPrefsFile.Format( NCS_T("%s%s"), pHomeDir, NCS_T("/\.erm/ncsuserprefs.xml") );@sUserPrefsFile = pHomeDir; sUserPrefsFile += NCS_T("/.erm/ncsuserprefs.xml");@' \
    Source/C/NCSUtil/NCSPrefsXML.cpp
autoreconf -fi
./configure --prefix=/opt/ecw-sdk --disable-static CXXFLAGS='-O2 -std=gnu++98'
make -j6
mkdir -p /opt/ecw-sdk/include
make install 'includeHEADERS_INSTALL=install -m 644'

install -D -m 0644 License.txt /out/usr/share/doc/libecwj2/License.txt
printf '%s\nSHA-256: %s\n' "$ECW_SOURCE_URL" "$ECW_SOURCE_SHA256" \
    > /out/usr/share/doc/libecwj2/source.txt
mkdir -p /out/usr/local/lib
cp -a /opt/ecw-sdk/lib/libNCS*.so* /out/usr/local/lib/
EOF

ARG GDAL_SOURCE_SHA256=0c53ced95d29474236487202709b49015854f8e02e35e44ed0f4f4e12a7966ce
RUN <<'EOF'
set -eu
test "$(gdalinfo --version | cut -d ' ' -f2 | tr -d ',')" = "$GDAL_VERSION"
curl -fsSL --retry 3 "https://download.osgeo.org/gdal/${GDAL_VERSION}/gdal-${GDAL_VERSION}.tar.xz" \
    -o /tmp/gdal.tar.xz
printf '%s  /tmp/gdal.tar.xz\n' "$GDAL_SOURCE_SHA256" | sha256sum -c -
tar -xJf /tmp/gdal.tar.xz -C /tmp
cmake -S "/tmp/gdal-${GDAL_VERSION}" -B /tmp/gdal-build -G Ninja \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF -DBUILD_APPS=OFF \
    -DBUILD_PYTHON_BINDINGS=OFF -DBUILD_JAVA_BINDINGS=OFF \
    -DGDAL_USE_EXTERNAL_LIBS=OFF -DGDAL_BUILD_OPTIONAL_DRIVERS=OFF \
    -DOGR_BUILD_OPTIONAL_DRIVERS=OFF -DGDAL_USE_ECW=ON \
    -DGDAL_ENABLE_DRIVER_ECW=ON -DGDAL_ENABLE_DRIVER_ECW_PLUGIN=ON \
    -DECW_ROOT=/opt/ecw-sdk
cmake --build /tmp/gdal-build --target gdal_ECW_JP2ECW --parallel 6
plugin=$(find /tmp/gdal-build -type f -name gdal_ECW_JP2ECW.so)
install -D -m 0644 "$plugin" "/out/usr/lib/$(gcc -print-multiarch)/gdalplugins/gdal_ECW_JP2ECW.so"
EOF

FROM ${GEOSERVER_BASE}
ARG GDAL_VERSION

LABEL maintainer="barisariburnu"
LABEL description="GeoServer with Oracle Spatial/Locator and GDAL ECW support"

# Oracle i18n desteğini ekle (WE8ISO8859P9 gibi karakter setleri için gerekli)
# Not: ojdbc17 zaten base image'da mevcut (v23.7.0.25.01)
ARG ORACLE_NLS_VERSION=23.7.0.25.01
ARG GEOSERVER_LIB_DIR=/usr/local/tomcat/webapps/geoserver/WEB-INF/lib

RUN curl -fSL -o ${GEOSERVER_LIB_DIR}/orai18n-${ORACLE_NLS_VERSION}.jar \
    "https://repo1.maven.org/maven2/com/oracle/database/nls/orai18n/${ORACLE_NLS_VERSION}/orai18n-${ORACLE_NLS_VERSION}.jar"

COPY --from=ecw-builder /out/ /
# Kartoza can unpack this archive again after syncing the Java bindings.
RUN zip -dq "${REQUIRED_PLUGINS_DIR}/gdal-plugin.zip" gdal-3.2.0.jar \
    && zip -jq "${REQUIRED_PLUGINS_DIR}/gdal-plugin.zip" "/usr/share/java/gdal-${GDAL_VERSION}.jar" \
    && ldconfig \
    && gdalinfo --format ECW
