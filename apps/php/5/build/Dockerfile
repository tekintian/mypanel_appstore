ARG PHP_IMAGE
FROM ${PHP_IMAGE}

ARG PHP_EXTENSIONS
ARG CONTAINER_PACKAGE_URL


COPY data/install-ext /usr/local/bin/
COPY ./data /tmp/data
COPY data/extensions.list /tmp/extensions.list
RUN chmod uga+x /usr/local/bin/install-ext \
    && mkdir -p /tmp/data \
    && while read name url proto ext; do \
         [ -z "$name" ] && continue; \
         if ! curl -fsSL --retry 3 --connect-timeout 20 -m 300 -o "/tmp/data/${name}.tgz" "$url"; then \
           echo "WARN: download failed for ${name}, fallback to pecl install ${ext}"; \
           continue; \
         fi; \
       done < /tmp/extensions.list

ENV PHP_INI_SCAN_DIR=/usr/local/etc/php/conf.d

RUN install-ext ${PHP_EXTENSIONS}

RUN pear config-set php_ini /usr/local/etc/php/php.ini

RUN usermod -u 1000 www-data && groupmod -g 1000 www-data

ENTRYPOINT ["supervisord", "--nodaemon", "--configuration", "/etc/supervisord.conf"]

WORKDIR /www
