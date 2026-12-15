#version 300 es
// Radial-turned brushed aluminum | 6061-T6 dial
// Hash without Sine: David Hoskins. Smooth CSG: Inigo Quilez.
// ACES fit: Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-01-radial-turned-brushed-aluminum
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Hash & Procedural Utilities
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise1D(float x) {
    float i = floor(x);
    float f = fract(x);
    float u = f * f * (3.0 - 2.0 * f);
    return mix(hash12(vec2(i, .713*i)), hash12(vec2(i+1., .713*(i+1.))), u);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// -----------------------------------------------------------------------------
// Geometry: Precision CNC-Machined Aluminum Dial / Puck
// Grounded cleanly on y = 0.0
// -----------------------------------------------------------------------------
float mapHero(vec3 p) {
    float r = length(p.xz);
    float ang = atan(p.z, p.x+1e-8);

    // Fine vertical knurled flutes on the outer cylindrical wall
    float knurlMask = smoothstep(0.044, 0.065, p.y)
                    * (1.-smoothstep(.286,.307,p.y))
                    * smoothstep(0.92, 1.02, r);
    float knurl = (.5+.5*cos(ang*132.)) * .010 * knurlMask;

    // Lower main cylindrical body: r <= 1.05, y in [0.0, 0.39]
    float dCyl = max(r - 1.05 + knurl, abs(p.y - 0.195) - 0.195);

    // 45-deg outer top chamfer: cuts corner (r=1.05, y=0.39)
    float dTopChamfer = (r + p.y - 1.385) * 0.70710678;

    // Subtle bottom relief chamfer for crisp grounded shadow line
    float dBotChamfer = (r - p.y - 1.034) * 0.70710678;

    float dLower = smax(dCyl, max(dTopChamfer, dBotChamfer),.005);
    // Parting-tool relief at both ends of the straight knurl
    float endCut = abs(abs(p.y-.1755)-.1255);
    float recess=max(1.033-r,(endCut+.5*(1.05-r)-.015)*.89);
    dLower=smax(dLower,-recess,.003);

    // Raised inner deck (stepped rim): r <= 0.855, y in [0.35, 0.44]
    float dDeck = max(r - 0.855, abs(p.y - 0.395) - 0.045);
    float dDeckChamfer = (r + p.y - 1.268) * 0.70710678;
    dDeck = smax(dDeck, dDeckChamfer,.005);

    // Subtle CNC fillet joining shoulder and raised deck
    float dBody = smin(dLower, dDeck, 0.007);

    // Stepped center bore with 45-deg countersink chamfer
    float dCountersink = (r - p.y + 0.155) * 0.70710678; // r=0.285 at y=0.44, r=0.235 at y=0.39
    float dUpperBore = max(smin(r - 0.235, dCountersink,.004), 0.175 - p.y);
    float dLowerBore = r - 0.155;
    float dHole = smin(dUpperBore, dLowerBore,.006);

    float d = smax(dBody, -dHole, 0.003);

    // Precision machined index dimple on outer shoulder shelf
    vec3 dimplePos = vec3(0.925 * cos(0.89), 0.410, 0.925 * sin(0.89));
    float dDimple = length(p - dimplePos) - 0.038;
    d = smax(d, -dDimple, 0.0025);

    return d;
}

float map(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-weight tetrahedral normal (exact zero-bug contract)
vec3 calcNormal(vec3 p) {
    const float e = 0.00024;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Clean hero-only soft shadow (no ph!)
float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + rd * t);
        if (h < 0.0005) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.012 + 0.048 * float(i);
        float d = map(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.4 * occ, 0.12, 1.0);
}

// -----------------------------------------------------------------------------
// Project the circular tool lay into half-vector slope space. Broad radial
// slopes and narrow tangential slopes make each source produce two fans.
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float fan(vec3 v,vec3 light,vec3 t,vec3 b,vec3 n,float width,float spread){
    vec3 h=v+light;
    float d=max(.15,dot(h,n));
    float a=dot(t,h)/(width*d), c=dot(b,h)/(spread*d);
    float q=a*a+c*c;
    return (.81*exp(-q)+.19/sq(1.+.32*q))*smoothstep(.0,.42,dot(light,n));
}
vec3 cards(vec3 r,float blur){
    // Tall diffusers reflected by the turned bevels and the knurl lands
    vec2 dir=r.xz/max(.001,length(r.xz));
    float a=length(dir-vec2(-.8,.6));
    float b=length(dir-vec2(.48,.87727));
    float c=length(dir-vec2(.94,-.34117));
    vec3 wall=vec3(.048,.058,.074)+vec3(.12,.13,.15)*(.5+.5*dir.x);
    wall+=vec3(1.8,1.7,1.55)*bell(a/(.31+blur));
    wall+=vec3(.78,.88,1.05)*bell(b/(.17+blur));
    wall+=vec3(1.3,1.41,1.54)*bell(c/(.39+blur));
    wall+=vec3(.72,.77,.88)*bell((a-.53)/(.035+blur));
    wall+=vec3(.8,.78,.72)*bell((r.y-.16)/(.11+blur));
    return mix(vec3(.32,.35,.39),wall,smoothstep(.02,.31,length(r.xz)));
}
float px,finish;
vec3 key,rim;
vec3 sampleDial(vec2 uv){
    vec3 v=normalize(vec3(0.,.92,1.));
    vec3 center=uCamMode==1?vec3(.399,.44,.31):vec3(0.,.21,0.);
    vec3 ro=center+vec3(uv.x,v.z*uv.y,-v.y*uv.y)+v*3.;
    float floorT=ro.y/v.y;
    float t=(ro.y-.441)/v.y;
    float h=1.;
    for(int i=0;i<136;i++){
        if(t>floorT)break;
        h=mapHero(ro-t*v);
        if(h<.000055)break;
        t+=h*.76;
    }
    if(t>floorT || h>=.000055){
        vec3 p=ro-floorT*v;
        float gap=max(0.,length(p.xz)-1.034);
        float sh=calcSoftShadow(p+vec3(0,.014,0),key,3.,3.2);
        float pool=exp(-.42*dot(p.xz+vec2(.8,.38),p.xz+vec2(.8,.38)));
        float grain=.84+.12*noise2D(p.xz*14.)+.21*noise2D(p.xz*355.);
        return vec3(.038,.048,.061)*grain*(.43+pool)*(.32+.68*sh)*(.26+.74*(1.-exp(-10.*gap)));
    }
    vec3 p=ro-t*v,n=calcNormal(p);
    float r=length(p.xz);
    vec3 radial=vec3(p.x,0.,p.z)/r;
    vec3 tangent=vec3(-radial.z,0.,radial.x);
    float axial=smoothstep(.88,.998,n.y);
    float cut=n.y>.85?r:p.y;
    float brush=noise1D(cut*173.+.72)-.5;
    float fine=noise1D(cut*463.+.18)-.5;
    float dust=noise2D((p.xz+vec2(.31,.72)*p.y)*542.)-.5;
    float arc=noise2D(vec2(cut*305.,dot(p.xz,vec2(6.,4.))))-.5;
    float feed=.40*brush+.89*fine*bell(px*285.)+.41*arc+.25*dust;
    float ao=calcAO(p,n);
    float grip=smoothstep(.98,1.025,r)*(1.-smoothstep(.27,.32,p.y))*smoothstep(.035,.08,p.y);
    float stria=noise2D(vec2(dot(p.xz,vec2(531.,-277.)),p.y*9.))-.5;
    feed=mix(feed, .60*stria+.28*dust+.1*feed,grip);
    feed+=.47*(noise1D(cut*1049.+.33)-.5)*bell(px*542.);
    vec3 bn=normalize(cross(n,tangent)+vec3(0.,.00001,0.));
    vec3 ns=normalize(n+bn*feed*(.083+.08*finish)+tangent*.017*dust);
    vec3 refl=reflect(-v,ns);
    vec3 env=cards(normalize(refl+.23*p),.024+.08*finish);
    env*=.54+.46*smoothstep(-.72,.10,refl.y);
    vec3 specHalf=normalize(key+v);
    env+=vec3(.56,.52,.46)*exp(-36.*max(0.,1.-dot(specHalf,ns)));
    float sides=smoothstep(.95,1.03,r)*(1.-smoothstep(.32,.5,abs(n.y)));
    // The vertical grip reflects the support below and broad skylight from
    // its axial roughness lobe. Recessed roots receive less reflected light.
    float root=smoothstep(1.032,1.05,r);
    env*=mix(1.,(.18+.49*root)*(.35+.65*smoothstep(.0,.31,p.y)),sides);
    if(r<.29){
        float depth=max(.0,.44-p.y);
        env*=.035+.965*exp(-10.*depth);
    }
    if(axial>0.){
        float w=.052+.065*finish;
        float spread=(.42+.20*finish)*(1.+.32*feed);
        float f=fan(v,key,tangent,bn,ns,w,spread);
        float g=fan(v,rim,tangent,bn,ns,w*.73,spread*.88);
        vec3 face=vec3(.056,.067,.083)*(.84+.36*p.x+.23*p.z);
        face+=vec3(1.64,1.53,1.39)*f+vec3(.75,.91,1.1)*g;
        face+=vec3(.33,.36,.40)*fan(v,normalize(vec3(.19,.92,-.46)),tangent,bn,ns,.12,spread);
        if(r<.24)face*=.22;
        if(r>.854)face*=.58+.42*smoothstep(.855,.92,r);
        env=mix(env,face,axial);
    }
    vec2 mark=p.xz-.925*vec2(cos(.89),sin(.89));
    float inside=(1.-smoothstep(.030,.033,length(mark)))*smoothstep(.35,.37,p.y);
    vec3 cup=cards(reflect(-v,n),.1)*(.27+.35*smoothstep(.371,.39,p.y));
    env=mix(env,cup,inside);
    return env*vec3(.913,.921,.925)*ao*ao*(1.+feed*(.47+.13*finish)+.09*dust);
}
void main(){
    float phase=TAU*fract(uTime/3.)-2.51327412;
    float sweep=.57*sin(phase);
    key=normalize(uLightMode==2?vec3(-.98,.23,-.18):
                  uLightMode==3?vec3(-.4,.48,-1.):vec3(-.76,.92,-.41));
    key.xz=rot2(sweep)*key.xz;
    rim=normalize(vec3(.66,.83,-.32));
    rim.xz=rot2(.36*sin(phase+.62))*rim.xz;
    finish=clamp(uOpen,0.,1.);
    px=uCamMode==1?.76/uResolution.y:max(2.55/uResolution.x,2.04/uResolution.y);
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 off=rot2(float(i)*PI*.5)*vec2(.375,.125);
        vec3 x=sampleDial((gl_FragCoord.xy+off-.5*uResolution)*px);
        col+=.25*clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);
    }
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(col,vec3(.454545)),1.);
}
