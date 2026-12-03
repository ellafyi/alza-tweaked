FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y clang lld cmake ninja-build git make pkg-config libffi-dev libxml2-dev \
    libxslt1-dev libgnutls28-dev libicu-dev libcurl4-gnutls-dev zlib1g-dev libbsd-dev ca-certificates curl
RUN echo /usr/local/lib > /etc/ld.so.conf.d/local.conf \
 && echo /usr/GNUstep/System/Library/Libraries >> /etc/ld.so.conf.d/local.conf \
 && echo /usr/GNUstep/Local/Library/Libraries >> /etc/ld.so.conf.d/local.conf
RUN git clone --depth 1 https://github.com/swiftlang/swift-corelibs-libdispatch /src/libdispatch \
 && cmake -S /src/libdispatch -B /b/dispatch -G Ninja -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ -DBUILD_TESTING=OFF \
 && ninja -C /b/dispatch install && ldconfig
RUN git clone --depth 1 --recursive https://github.com/gnustep/libobjc2 /src/libobjc2 \
 && cmake -S /src/libobjc2 -B /b/objc2 -G Ninja -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ -DTESTS=OFF \
 && ninja -C /b/objc2 install && ldconfig
RUN git clone --depth 1 https://github.com/gnustep/tools-make /src/make && cd /src/make \
 && CC=clang CXX=clang++ ./configure --with-layout=gnustep --disable-importing-config-file --enable-native-objc-exceptions \
    --enable-objc-arc --with-library-combo=ng-gnu-gnu --with-runtime-abi=gnustep-2.2 \
 && make install
RUN . /usr/GNUstep/System/Library/Makefiles/GNUstep.sh \
 && git clone --depth 1 https://github.com/gnustep/libs-base /src/base && cd /src/base \
 && CC=clang CXX=clang++ ./configure || (tail -60 config.log; exit 1)
RUN . /usr/GNUstep/System/Library/Makefiles/GNUstep.sh && cd /src/base && make -j8 && make install && ldconfig
