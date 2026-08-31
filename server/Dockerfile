FROM golang:1.27 AS build
WORKDIR /src
COPY go.mod ./
COPY *.go ./
RUN CGO_ENABLED=0 go build -trimpath -o /clipbridge-server . && mkdir -p /data

FROM scratch
COPY --from=build /clipbridge-server /clipbridge-server
COPY --from=build --chown=65532:65532 /data /data
USER 65532:65532
ENV CLIPBRIDGE_ADDR=0.0.0.0:8787
ENV CLIPBRIDGE_DB=/data/clipbridge.json
EXPOSE 8787
ENTRYPOINT ["/clipbridge-server"]
