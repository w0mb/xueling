FROM ghcr.io/cirruslabs/flutter:stable@sha256:46691e311715845de03a3ba4753a475476936805b29431b1f00f1816981033f8
ARG SDK_REVISION=493b58a7f990b9f69491a0116208c713946ece77
RUN git clone --depth 1 --branch 3.50.3 https://github.com/flutter/flutter.git /opt/xueling-flutter && \
    test "$(git -C /opt/xueling-flutter rev-parse HEAD)" = "$SDK_REVISION"
ENV FLUTTER_ROOT=/opt/xueling-flutter FLUTTER_HOME=/opt/xueling-flutter
ENV PATH="/opt/xueling-flutter/bin:/opt/xueling-flutter/bin/cache/dart-sdk/bin:${PATH}"
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
RUN flutter test
ARG LISTING_API_URL=http://10.0.2.2:8731/api/v1
ARG GEO_COUNTRY_URL=
RUN flutter build apk --debug --dart-define=LISTING_API_URL=${LISTING_API_URL} --dart-define=GEO_COUNTRY_URL=${GEO_COUNTRY_URL}
