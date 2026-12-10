ARG PHP_IMAGE
FROM ${PHP_IMAGE}

ARG TZ
ARG PHP_EXTENSIONS
ARG CONTAINER_PACKAGE_URL

RUN PACKAGE_HOST="${CONTAINER_PACKAGE_URL#http://}" \
    && PACKAGE_HOST="${PACKAGE_HOST#https://}" \
    && if [ -n "$PACKAGE_HOST" ]; then \
         sed -i "s|dl-cdn.alpinelinux.org|${PACKAGE_HOST}|g" /etc/apk/repositories; \
       fi

ADD ./data/install-php-extensions /usr/local/bin/
RUN chmod uga+x /usr/local/bin/install-php-extensions

COPY ./data /tmp/data
WORKDIR /tmp/data
RUN chmod +x install.sh \
    && sh install.sh \
    && rm -rf /tmp/data


RUN apk --no-cache add tzdata \
    && cp "/usr/share/zoneinfo/$TZ" /etc/localtime \
    && echo "$TZ" > /etc/timezone

RUN curl -o /usr/bin/composer https://mirrors.aliyun.com/composer/composer.phar \
    && chmod +x /usr/bin/composer
ENV COMPOSER_HOME=/tmp/composer

RUN apk --no-cache add shadow && usermod -u 1000 www-data && groupmod -g 1000 www-data

WORKDIR /www
