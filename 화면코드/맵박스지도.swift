import SwiftUI
import WebKit

// 맵박스 공식 지도 엔진으로 지도를 그립니다.
// 내 위치는 폰·맥이 재서 지도 위에 올립니다. 지도 암호는 빌드할 때 넣은 값을 읽습니다.

#if os(iOS)
// 웹 화면의 스크롤이 두 손가락 확대와 한 손가락 옮기기를 삼키지 않게 합니다.
// 인식기는 화면이 붙은 뒤에 생기므로, 레이아웃마다 다시 끕니다.
final class MapGestureWebView: WKWebView {
    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        isOpaque = false
        backgroundColor = .black
        releasePageGestures()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        releasePageGestures()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        releasePageGestures()
    }

    func releasePageGestures() {
        let scroll = scrollView
        scroll.isScrollEnabled = false
        scroll.bounces = false
        scroll.delaysContentTouches = false
        scroll.canCancelContentTouches = false
        for recognizer in scroll.gestureRecognizers ?? [] {
            if recognizer is UIPinchGestureRecognizer || recognizer is UIPanGestureRecognizer {
                recognizer.isEnabled = false
            }
        }
    }
}
#endif

struct MapPin: Identifiable {
    var id: String
    var name: String
    var latitude: Double
    var longitude: Double
    var score: Int
    var selected: Bool
    /// 식당, 숙소, 일반 검색 핀입니다. 비어 있으면 낚시 점수 핀입니다.
    var marker: String = ""
    /// 원 안 낚시 핀에만 적습니다. 이름과 성공률입니다. 비어 있으면 글자를 그리지 않습니다.
    var label: String = ""
}

struct MapboxMapView: View {
    var token: String
    var latitude: Double
    var longitude: Double
    var userLat: Double?
    var userLon: Double?
    /// 반경 원의 중심입니다. 카메라 중심과 다릅니다. 없으면 원을 그리지 않습니다.
    var circleLat: Double?
    var circleLon: Double?
    var radiusKm: Double
    var flyToken: Int
    var fitToken: Int
    var route: [[Double]]
    var pins: [MapPin]
    var overlays: MapOverlayBundle = .empty
    var onSave: (Double, Double) -> Void
    var onSelect: (String) -> Void
    var onMove: (Double, Double) -> Void
    var onMap: (Bool) -> Void

    var body: some View {
        MapboxWebView(
            token: token,
            latitude: latitude,
            longitude: longitude,
            userLat: userLat,
            userLon: userLon,
            circleLat: circleLat,
            circleLon: circleLon,
            radiusKm: radiusKm,
            flyToken: flyToken,
            fitToken: fitToken,
            route: route,
            pins: pins,
            overlays: overlays,
            onSave: onSave,
            onSelect: onSelect,
            onMove: onMove,
            onMap: onMap
        )
    }
}

#if os(iOS)
private struct MapboxWebView: UIViewRepresentable {
    var token: String
    var latitude: Double
    var longitude: Double
    var userLat: Double?
    var userLon: Double?
    var circleLat: Double?
    var circleLon: Double?
    var radiusKm: Double
    var flyToken: Int
    var fitToken: Int
    var route: [[Double]]
    var pins: [MapPin]
    var overlays: MapOverlayBundle
    var onSave: (Double, Double) -> Void
    var onSelect: (String) -> Void
    var onMove: (Double, Double) -> Void
    var onMap: (Bool) -> Void

    func makeCoordinator() -> MapCoordinator {
        MapCoordinator(onSave: onSave, onSelect: onSelect, onMove: onMove, onMap: onMap)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = MapGestureWebView(frame: .zero, configuration: context.coordinator.configuration)
        webView.navigationDelegate = context.coordinator
        webView.releasePageGestures()
        webView.loadHTMLString(MapPage.html, baseURL: URL(string: "https://api.mapbox.com"))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        (webView as? MapGestureWebView)?.releasePageGestures()
        context.coordinator.onSave = onSave
        context.coordinator.onSelect = onSelect
        context.coordinator.onMove = onMove
        context.coordinator.onMap = onMap
        context.coordinator.push(webView, state: currentState())
    }

    private func currentState() -> MapState {
        MapState(token: token, latitude: latitude, longitude: longitude, userLat: userLat, userLon: userLon, circleLat: circleLat, circleLon: circleLon, radiusKm: radiusKm, flyToken: flyToken, fitToken: fitToken, route: route, pins: pins, overlays: overlays)
    }
}
#else
private struct MapboxWebView: NSViewRepresentable {
    var token: String
    var latitude: Double
    var longitude: Double
    var userLat: Double?
    var userLon: Double?
    var circleLat: Double?
    var circleLon: Double?
    var radiusKm: Double
    var flyToken: Int
    var fitToken: Int
    var route: [[Double]]
    var pins: [MapPin]
    var overlays: MapOverlayBundle
    var onSave: (Double, Double) -> Void
    var onSelect: (String) -> Void
    var onMove: (Double, Double) -> Void
    var onMap: (Bool) -> Void

    func makeCoordinator() -> MapCoordinator {
        MapCoordinator(onSave: onSave, onSelect: onSelect, onMove: onMove, onMap: onMap)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: context.coordinator.configuration)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(MapPage.html, baseURL: URL(string: "https://api.mapbox.com"))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onSave = onSave
        context.coordinator.onSelect = onSelect
        context.coordinator.onMove = onMove
        context.coordinator.onMap = onMap
        context.coordinator.push(webView, state: currentState())
    }

    private func currentState() -> MapState {
        MapState(token: token, latitude: latitude, longitude: longitude, userLat: userLat, userLon: userLon, circleLat: circleLat, circleLon: circleLon, radiusKm: radiusKm, flyToken: flyToken, fitToken: fitToken, route: route, pins: pins, overlays: overlays)
    }
}
#endif

private struct MapState {
    var token: String
    var latitude: Double
    var longitude: Double
    var userLat: Double?
    var userLon: Double?
    var circleLat: Double?
    var circleLon: Double?
    var radiusKm: Double
    var flyToken: Int
    var fitToken: Int
    var route: [[Double]]
    var pins: [MapPin]
    var overlays: MapOverlayBundle

    var zoom: Double {
        let value = 14 - log2(max(radiusKm, 1) / 2)
        return min(14.5, max(8, value))
    }

    var json: String {
        var pinObjects: [[String: Any]] = []
        for pin in pins {
            pinObjects.append([
                "id": pin.id,
                "name": pin.name,
                "lat": pin.latitude,
                "lon": pin.longitude,
                "score": pin.score,
                "selected": pin.selected,
                "marker": pin.marker,
                "label": pin.label,
            ])
        }
        var object: [String: Any] = [
            "token": token,
            "lat": latitude,
            "lon": longitude,
            "radius": radiusKm * 1000,
            "zoom": zoom,
            "fly": flyToken,
            "fit": fitToken,
            "route": route,
            "pins": pinObjects,
            "overlays": [
                "farm": ["type": "FeatureCollection", "features": overlays.showFarm ? overlays.farmFeatures : []],
                "warn": ["type": "FeatureCollection", "features": overlays.showWarn ? overlays.warnFeatures : []],
                "sea": ["type": "FeatureCollection", "features": overlays.showSea ? overlays.seaFeatures : []],
                "index": ["type": "FeatureCollection", "features": overlays.showIndex ? overlays.indexFeatures : []],
            ],
        ]
        if let userLat, let userLon {
            object["userLat"] = userLat
            object["userLon"] = userLon
        }
        if let circleLat, let circleLon {
            object["circleLat"] = circleLat
            object["circleLon"] = circleLon
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
}

final class MapCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    var onSave: (Double, Double) -> Void
    var onSelect: (String) -> Void
    var onMove: (Double, Double) -> Void
    var onMap: (Bool) -> Void
    let configuration = WKWebViewConfiguration()
    private weak var webView: WKWebView?
    private var ready = false
    private var lastJSON = ""
    private var lastFly = -1

    init(onSave: @escaping (Double, Double) -> Void, onSelect: @escaping (String) -> Void, onMove: @escaping (Double, Double) -> Void, onMap: @escaping (Bool) -> Void) {
        self.onSave = onSave
        self.onSelect = onSelect
        self.onMove = onMove
        self.onMap = onMap
        super.init()
        configuration.userContentController.add(self, name: "naksi")
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        self.webView = webView
        deliver()
    }

    fileprivate func push(_ webView: WKWebView, state: MapState) {
        self.webView = webView
        let fly = state.flyToken != lastFly
        if fly { lastFly = state.flyToken }
        lastJSON = state.json
        if ready { deliver(forceFly: fly) }
    }

    private func deliver(forceFly: Bool = false) {
        guard ready, let webView else { return }
        let flyFlag = forceFly ? "true" : "false"
        webView.evaluateJavaScript("window.applyState(\(lastJSON), \(flyFlag))") { _, _ in }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if type == "save", let lat = Self.number(body["lat"]), let lon = Self.number(body["lon"]) {
            DispatchQueue.main.async { self.onSave(lat, lon) }
        } else if type == "select", let id = body["id"] as? String {
            DispatchQueue.main.async { self.onSelect(id) }
        } else if type == "move", let lat = Self.number(body["lat"]), let lon = Self.number(body["lon"]) {
            DispatchQueue.main.async { self.onMove(lat, lon) }
        } else if type == "map" {
            let ok = body["ok"] as? Bool ?? false
            DispatchQueue.main.async { self.onMap(ok) }
        }
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }
}

private enum MapPage {
    static let html = """
    <!DOCTYPE html>
    <html>
    <head>
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <link href="https://api.mapbox.com/mapbox-gl-js/v3.17.0/mapbox-gl.css" rel="stylesheet">
    <script src="https://api.mapbox.com/mapbox-gl-js/v3.17.0/mapbox-gl.js"></script>
    <style>
      html, body, #map { margin:0; height:100%; background:#071018; touch-action:none; -webkit-touch-callout:none; -webkit-user-select:none; user-select:none; }
      .mapboxgl-ctrl-attrib { font-size:10px; }
    </style>
    </head>
    <body>
    <div id="map"></div>
    <script>
    let map = null;
    let ready = false;
    function post(obj){ if (window.webkit && window.webkit.messageHandlers.naksi) window.webkit.messageHandlers.naksi.postMessage(obj); }
    function circle(lon, lat, radius) {
      const steps = 64, coords = [];
      for (let i = 0; i <= steps; i++) {
        const a = (i / steps) * Math.PI * 2;
        const dx = radius * Math.cos(a);
        const dy = radius * Math.sin(a);
        const dLat = dy / 111320;
        const dLon = dx / (111320 * Math.cos(lat * Math.PI / 180));
        coords.push([lon + dLon, lat + dLat]);
      }
      return coords;
    }
    function color(score){ if (score < 0) return '#f4f7ef'; if (score >= 75) return '#d6f25c'; if (score >= 60) return '#8fd3ff'; return '#ff6b4a'; }
    function pinColor(pin){
      if (pin.marker === 'restaurant') return '#ffb020';
      if (pin.marker === 'lodging') return '#c9a0ff';
      if (pin.marker === 'place') return '#8fd3ff';
      return color(pin.score);
    }
    function fitView(state){
      if (!map || !state || !state.fit || state.fit === window.__fit) return;
      window.__fit = state.fit;
      const spots = [];
      if (state.route && state.route.length > 1) {
        state.route.forEach(function(point){ if (point && point.length === 2) spots.push(point); });
      } else {
        (state.pins || []).forEach(function(pin){ if (pin.marker) spots.push([pin.lon, pin.lat]); });
        if (state.userLat != null) spots.push([state.userLon, state.userLat]);
      }
      if (!spots.length) return;
      map.stop();
      if (spots.length === 1) {
        map.flyTo({ center: spots[0], zoom: 15 });
        return;
      }
      const bounds = new mapboxgl.LngLatBounds(spots[0], spots[0]);
      spots.forEach(function(point){ bounds.extend(point); });
      map.fitBounds(bounds, { padding: 56, maxZoom: 16, duration: 800 });
    }
    function ensure(token, lon, lat, zoom) {
      if (map || !token) return;
      mapboxgl.accessToken = token;
      map = new mapboxgl.Map({
        container:'map',
        style:'mapbox://styles/mapbox/outdoors-v12',
        center:[lon, lat],
        zoom:zoom,
        dragPan:true,
        dragRotate:false,
        scrollZoom:true,
        touchZoomRotate:true,
        doubleClickZoom:true
      });
      map.addControl(new mapboxgl.NavigationControl({ showCompass:true }), 'bottom-right');
      map.addControl(new mapboxgl.ScaleControl({ unit:'metric' }), 'bottom-left');
        map.on('error', (event) => {
        const status = event && event.error && event.error.status;
        if (status === 401 || status === 403) post({ type:'map', ok:false });
      });
      map.on('load', () => {
        ready = true;
        post({ type:'map', ok:true });
        if (map.setLanguage) { try { map.setLanguage('ko'); } catch (e) {} }
        map.addSource('radius', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({ id:'radius-fill', type:'fill', source:'radius', paint:{ 'fill-color':'#1c8c86', 'fill-opacity':0.12 } });
        map.addLayer({ id:'radius-line', type:'line', source:'radius', paint:{ 'line-color':'#d6f25c', 'line-width':1.4 } });
        map.addSource('route', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({ id:'route-case', type:'line', source:'route', layout:{ 'line-cap':'round', 'line-join':'round' }, paint:{ 'line-color':'#071018', 'line-width':8 } });
        map.addLayer({ id:'route', type:'line', source:'route', layout:{ 'line-cap':'round', 'line-join':'round' }, paint:{ 'line-color':'#d6f25c', 'line-width':4 } });
        map.addSource('pins', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({ id:'pins', type:'circle', source:'pins', paint:{
          'circle-radius':['case', ['get','selected'], 11, 8],
          'circle-color':['get','color'],
          'circle-stroke-width':2,
          'circle-stroke-color':'#071018'
        }});
        const plateSize = 16;
        const plateData = new Uint8Array(plateSize * plateSize * 4);
        for (let i = 0; i < plateSize * plateSize; i++) {
          plateData[i * 4] = 247;
          plateData[i * 4 + 1] = 244;
          plateData[i * 4 + 2] = 234;
          plateData[i * 4 + 3] = 242;
        }
        if (!map.hasImage('label-plate')) {
          map.addImage('label-plate', { width: plateSize, height: plateSize, data: plateData }, {
            pixelRatio: 2,
            stretchX: [[2, 14]],
            stretchY: [[2, 14]],
            content: [2, 2, 14, 14]
          });
        }
        map.addLayer({
          id:'pin-labels',
          type:'symbol',
          source:'pins',
          filter:['!=', ['get','label'], ''],
          layout:{
            'icon-image':'label-plate',
            'icon-text-fit':'both',
            'icon-text-fit-padding':[5, 8, 5, 8],
            'text-field':['get','label'],
            'text-font':['DIN Pro Medium', 'Arial Unicode MS Regular'],
            'text-size':15,
            'text-line-height':1.2,
            'text-max-width':10,
            'text-variable-anchor':['top','bottom','left','right'],
            'text-radial-offset':1.15,
            'text-justify':'auto',
            'text-allow-overlap':false,
            'text-optional':true,
            'text-padding':2,
            'symbol-sort-key':['*', -1, ['get','score']]
          },
          paint:{
            'text-color':'#102018',
            'text-halo-color':'#f7f4ea',
            'text-halo-width':0
          }
        });
        map.addSource('user', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({ id:'user', type:'circle', source:'user', paint:{ 'circle-radius':7, 'circle-color':'#ffffff', 'circle-stroke-width':3, 'circle-stroke-color':'#1c8c86' } });
        map.addSource('farm', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({ id:'farm-fill', type:'fill', source:'farm', paint:{ 'fill-color':'#ff9f1c', 'fill-opacity':0.22 } });
        map.addLayer({ id:'farm-line', type:'line', source:'farm', paint:{ 'line-color':'#ff9f1c', 'line-width':1.6 } });
        map.addSource('warn', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({ id:'warn-fill', type:'fill', source:'warn', paint:{ 'fill-color':'#ff4d4d', 'fill-opacity':0.16 } });
        map.addLayer({ id:'warn-line', type:'line', source:'warn', paint:{ 'line-color':'#ff6b4a', 'line-width':1.2, 'line-dasharray':[2,1] } });
        map.addSource('sea', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({
          id:'sea-label', type:'symbol', source:'sea',
          layout:{
            'text-field':['get','label'],
            'text-font':['DIN Pro Medium', 'Arial Unicode MS Regular'],
            'text-size':13,
            'text-offset':[0, 1.2],
            'text-anchor':'top',
            'text-max-width':14,
            'text-allow-overlap':true
          },
          paint:{ 'text-color':'#e8f7ff', 'text-halo-color':'#071018', 'text-halo-width':1.4 }
        });
        map.addLayer({ id:'sea-dot', type:'circle', source:'sea', paint:{ 'circle-radius':5, 'circle-color':'#8fd3ff', 'circle-stroke-width':2, 'circle-stroke-color':'#071018' } });
        map.addSource('index', { type:'geojson', data:{ type:'FeatureCollection', features:[] } });
        map.addLayer({ id:'index-dot', type:'circle', source:'index', paint:{ 'circle-radius':7, 'circle-color':'#c9a0ff', 'circle-stroke-width':2, 'circle-stroke-color':'#071018' } });
        map.addLayer({
          id:'index-label', type:'symbol', source:'index',
          layout:{
            'text-field':['get','label'],
            'text-font':['DIN Pro Medium', 'Arial Unicode MS Regular'],
            'text-size':12,
            'text-offset':[0, 1.1],
            'text-anchor':'top',
            'text-max-width':10,
            'text-optional':true
          },
          paint:{ 'text-color':'#f4e9ff', 'text-halo-color':'#071018', 'text-halo-width':1.2 }
        });
        let holdTimer = null;
        let holdOrigin = null;
        let holdLngLat = null;
        let holdStarted = 0;
        let lastSave = 0;
        let suppressSelect = 0;
        function askSave(lngLat) {
          if (!lngLat) return;
          const now = Date.now();
          if (now - lastSave < 700) return;
          lastSave = now;
          suppressSelect = now;
          post({ type:'save', lat: lngLat.lat, lon: lngLat.lng });
        }
        function clearHold() {
          if (holdTimer) clearTimeout(holdTimer);
          holdTimer = null;
          holdOrigin = null;
          holdLngLat = null;
          holdStarted = 0;
        }
        map.getCanvas().addEventListener('contextmenu', (event) => { event.preventDefault(); });
        map.on('contextmenu', (event) => {
          if (event.preventDefault) event.preventDefault();
          const raw = event.originalEvent;
          if (raw && raw.preventDefault) raw.preventDefault();
          askSave(event.lngLat);
        });
        map.on('touchstart', (event) => {
          const raw = event.originalEvent;
          const touches = raw && raw.touches;
          if (!touches || touches.length !== 1 || !event.lngLat || !event.point) {
            clearHold();
            return;
          }
          clearHold();
          holdOrigin = { x: event.point.x, y: event.point.y };
          holdLngLat = event.lngLat;
          holdStarted = Date.now();
          const lngLat = event.lngLat;
          holdTimer = setTimeout(() => {
            holdTimer = null;
            holdOrigin = null;
            holdLngLat = null;
            holdStarted = 0;
            askSave(lngLat);
          }, 500);
        });
        map.on('touchmove', (event) => {
          if (!holdTimer || !holdOrigin || !event.point) return;
          const raw = event.originalEvent;
          const touches = raw && raw.touches;
          if (touches && touches.length !== 1) { clearHold(); return; }
          const dx = event.point.x - holdOrigin.x;
          const dy = event.point.y - holdOrigin.y;
          if (dx * dx + dy * dy > 256) clearHold();
        });
        map.on('touchend', () => { clearHold(); });
        map.on('touchcancel', () => {
          const lngLat = holdLngLat;
          const elapsed = holdStarted ? Date.now() - holdStarted : 0;
          clearHold();
          if (elapsed >= 450 && lngLat) askSave(lngLat);
        });
        map.on('click', 'pin-labels', (event) => {
          if (Date.now() - suppressSelect < 800) return;
          const feature = event.features && event.features[0];
          const id = feature && feature.properties && feature.properties.id;
          if (!id) return;
          if (event.preventDefault) event.preventDefault();
          const raw = event.originalEvent;
          if (raw && raw.stopPropagation) raw.stopPropagation();
          post({ type:'select', id: String(id) });
        });
        map.on('mouseenter', 'pin-labels', () => { map.getCanvas().style.cursor = 'pointer'; });
        map.on('mouseleave', 'pin-labels', () => { map.getCanvas().style.cursor = ''; });
        map.on('moveend', () => {
          const c = map.getCenter();
          post({ type:'move', lat: c.lat, lon: c.lng });
        });
        if (window.__pending) window.applyState(window.__pending, window.__pendingFly);
      });
    }
    window.applyState = function(state, fly) {
      window.__pending = state;
      window.__pendingFly = fly;
      if (!state || !state.token) return;
      ensure(state.token, state.lon, state.lat, state.zoom);
      if (!map || !ready) return;
      if (fly) map.flyTo({ center:[state.lon, state.lat], zoom: state.zoom });
      if (state.circleLat == null || state.circleLon == null) {
        map.getSource('radius').setData({ type:'FeatureCollection', features:[] });
      } else {
        const ring = circle(state.circleLon, state.circleLat, state.radius);
        map.getSource('radius').setData({ type:'Feature', geometry:{ type:'Polygon', coordinates:[ring] } });
      }
      const features = (state.pins || []).map(pin => ({
        type:'Feature',
        properties:{ id: pin.id, name: pin.name, score: pin.score, selected: !!pin.selected, marker: pin.marker || '', color: pinColor(pin), label: pin.label || '' },
        geometry:{ type:'Point', coordinates:[pin.lon, pin.lat] }
      }));
      map.getSource('pins').setData({ type:'FeatureCollection', features: features });
      const line = (state.route && state.route.length > 1) ? [{
        type:'Feature', properties:{}, geometry:{ type:'LineString', coordinates: state.route }
      }] : [];
      map.getSource('route').setData({ type:'FeatureCollection', features: line });
      const userFeatures = (state.userLat == null) ? [] : [{
        type:'Feature', properties:{}, geometry:{ type:'Point', coordinates:[state.userLon, state.userLat] }
      }];
      map.getSource('user').setData({ type:'FeatureCollection', features: userFeatures });
      const overlays = state.overlays || {};
      const empty = { type:'FeatureCollection', features:[] };
      if (map.getSource('farm')) map.getSource('farm').setData(overlays.farm || empty);
      if (map.getSource('warn')) map.getSource('warn').setData(overlays.warn || empty);
      if (map.getSource('sea')) map.getSource('sea').setData(overlays.sea || empty);
      if (map.getSource('index')) map.getSource('index').setData(overlays.index || empty);
      fitView(state);
    };
    </script>
    </body>
    </html>
    """
}
