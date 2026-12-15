#version 300 es
precision highp float;
precision highp int;

out vec4 fragColor;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
const float PI = 3.14159265359;
const float TAU = 6.28318530718;
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = rot * p * 2.04 + vec2(13.7, 7.1);
        a *= 0.5;
    }
    return v;
}

// Angular crushed-aggregate Voronoi: returns (F1, edgeDist = F2 - F1, cellId)
vec3 voronoiAggregate(vec2 x) {
    vec2 n = floor(x);
    vec2 f = fract(x);
    float md1 = 8.0;
    float md2 = 8.0;
    vec2 bestCell = vec2(0.0);

    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + (0.12 + 0.76 * o) - f;
            float d = dot(r, r);
            if (d < md1) {
                md2 = md1;
                md1 = d;
                bestCell = n + g;
            } else if (d < md2) {
                md2 = d;
            }
        }
    }
    float f1 = sqrt(md1);
    float f2 = sqrt(md2);
    return vec3(f1, f2 - f1, hash12(bestCell));
}
// Exact unpolarized Fresnel amplitude reflection r(cosI, n1, n2)
vec2 fresnelRS_RP(float cosI, float n1, float n2) {
    float sinT2 = (n1 / n2) * (n1 / n2) * max(0.0, 1.0 - cosI * cosI);
    if (sinT2 >= 1.0) return vec2(1.0);
    float cosT = sqrt(max(0.0, 1.0 - sinT2));
    float rs = (n1 * cosI - n2 * cosT) / max(n1 * cosI + n2 * cosT, 1e-5);
    float rp = (n2 * cosI - n1 * cosT) / max(n2 * cosI + n1 * cosT, 1e-5);
    return vec2(rs, rp);
}

// Physically based Airy thin-film reflectance for Air (1.0) -> Motor Oil (1.48) -> Water (1.333)
// Evaluates 6 spectral bands mapped to linear sRGB for authentic rainbow interference.
vec3 airyThinFilmReflectance(float cosThetaI, float thicknessNm) {
    float n0 = 1.0;
    float n1 = 1.485; // hydrocarbon motor oil refractive index
    float n2 = 1.333; // water substrate

    float sinT1Sq = (n0 / n1) * (n0 / n1) * max(0.0, 1.0 - cosThetaI * cosThetaI);
    float cosThetaT = sqrt(max(0.0001, 1.0 - sinT1Sq));

    // Fresnel amplitudes at Air->Oil and Oil->Water interfaces
    vec2 r01 = fresnelRS_RP(cosThetaI, n0, n1);
    vec2 r12 = fresnelRS_RP(cosThetaT, n1, n2);

    // Note: Air->Oil (n0 < n1) has pi phase shift (encoded by negative sign in rs/rp);
    // Oil->Water (n1 > n2) has 0 phase shift. Standard Airy summation with signed r01, r12:
    // R = (r01^2 + r12^2 + 2*r01*r12*cos(delta)) / (1 + r01^2*r12^2 + 2*r01*r12*cos(delta))
    // where delta = 4*pi*n1*d*cosThetaT / lambda.
    float opd = 4.0 * PI * n1 * thicknessNm * cosThetaT;

    // 6-wavelength spectral basis (nm) and balanced linear sRGB sensitivity weights
    const float lambdas[6] = float[6](645.0, 595.0, 550.0, 505.0, 468.0, 435.0);
    const vec3 weights[6] = vec3[6](
        vec3(0.56, 0.04, 0.00),
        vec3(0.42, 0.24, 0.00),
        vec3(0.06, 0.50, 0.02),
        vec3(0.00, 0.24, 0.28),
        vec3(0.00, 0.04, 0.50),
        vec3(0.06, 0.00, 0.30)
    );

    vec3 rgb = vec3(0.0);
    vec3 wSum = vec3(0.0);
    for (int i = 0; i < 6; i++) {
        float phase = opd / lambdas[i];
        float c = cos(phase);

        // s-polarization Airy reflectance
        float rs01 = r01.x;
        float rs12 = r12.x;
        float Rs = (rs01 * rs01 + rs12 * rs12 + 2.0 * rs01 * rs12 * c) /
                   max(1.0 + rs01 * rs01 * rs12 * rs12 + 2.0 * rs01 * rs12 * c, 1e-5);

        // p-polarization Airy reflectance
        float rp01 = r01.y;
        float rp12 = r12.y;
        float Rp = (rp01 * rp01 + rp12 * rp12 + 2.0 * rp01 * rp12 * c) /
                   max(1.0 + rp01 * rp01 * rp12 * rp12 + 2.0 * rp01 * rp12 * c, 1e-5);

        float R = 0.5 * (Rs + Rp);
        rgb += weights[i] * R;
        wSum += weights[i];
    }

    vec3 specR = rgb / max(wSum, vec3(1e-4));
    // Boost chromatic purity slightly while preserving physical energy bounds
    float luma = dot(specR, vec3(0.2126, 0.7152, 0.0722));
    specR = mix(vec3(luma), specR, 1.38);
    return clamp(specR, 0.0, 0.98);
}

// Wet asphalt and motor oil | world coordinates in metres
// Hoskins hash, Narkowicz ACES, original study's Worley and Airy routines.
// See credit.md#shader-urban-lib-04-wet-asphalt-puddle-and-oil-slick
float sq(float x){return x*x;}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float phase,level;
float grade(vec2 p){
    vec2 q=p*vec2(1.85,2.64);
    q.y+=.32*q.x;
    float r=length(q)+.93*(fbm2(4.*p+13.)-.45)+.36*(fbm2(p*17.)-.5);
    return .024*smoothstep(.18,1.19,r)-.015;
}
// height, mineral exposure, mineral key, sand
vec4 mixRoad(vec2 p){
    float sand=vnoise2(535.*p);
    vec2 q=p+.004*(vec2(vnoise2(p*42.),vnoise2(p*41.+11.))-.5)+.0015*vec2(sand,vnoise2(p*380.+71.));
    vec3 a=voronoiAggregate(q*72.), b=voronoiAggregate(rot(.67)*q*162.);
    float ha=smoothstep(.02,.29,a.y)*(.43+.57*a.z)-a.x*.28;
    float hb=smoothstep(.0,.32,b.y)*(.29+.36*b.z)-b.x*.17;
    float h=max(ha,hb)+.21*(vnoise2(31.*p)-.5);
    return vec4(.004*(h-.44)+.0013*(sand-.5),smoothstep(.13,.55,h),ha>hb?a.z:b.z,sand);
}
float heightAt(vec2 p){return grade(p)+mixRoad(p).x;}
vec3 sky(vec3 d){
    vec2 k=d.xy/max(.25,-d.z);
    float h=k.y+.48*k.x;
    float roof=.81+.23*k.x+.26*smoothstep(.18,.24,k.x)-.13*smoothstep(-.38,-.33,k.x);
    vec3 c=mix(vec3(.38,.8,1.6),vec3(2.57,3.31,4.18),smoothstep(.46,1.17,h));
    vec2 w=vec2(k.x,h)*vec2(14.,9.);
    vec2 f=abs(fract(w)-.5);
    float glass=(1.-smoothstep(.22,.31,f.x))*(1.-smoothstep(.21,.34,f.y));
    vec3 wall=vec3(.09,.135,.19)+glass*mix(vec3(.25,.35,.49),vec3(8.,3.4,.92),smoothstep(.69,.9,hash12(floor(w))));
    c=mix(wall,c,smoothstep(roof-.043,roof+.043,h));
    // Reflected canopy over the near edge of the pool
    float cutoff=1.23-.16*k.x+.085*(fbm2(k*8.)-.5);
    c*=.065+.935*(1.-smoothstep(cutoff-.21,cutoff+.13,k.y));
    c+=vec3(.09,.23,.46)*smoothstep(1.2,1.65,k.y);
    c+=vec3(3.,1.75,.84)*exp(-sq((k.x+.35)/.13)-sq((h-.67)/.24));
    return mix(vec3(.12,.16,.22),c,smoothstep(.04,.4,-d.z));
}
// Decaying capillary wave packets, offset impact times across loop seam.
vec2 rain(vec2 p,vec2 origin,float start){
    float t=3.*fract(phase-start/3.);
    vec2 v=p-origin;
    float r=length(v), x=r-.245*t;
    float amp=.087*exp(-1.52*t-sq(x/(.031+.033*t)))*smoothstep(0.,.06,t)*(1.-smoothstep(.94,1.36,t));
    return v/max(.005,r)*amp*sin(238.*x+345.*x*x);
}
vec2 curl(vec2 p, vec2 center,float radius,float strength){
    vec2 d=p-center;
    return center+rot(strength*exp(-dot(d,d)/sq(radius)))*d;
}
vec2 film(vec2 p){
    p+=.045*(vec2(fbm2(13.*p+22.),fbm2(p*12.))-.47);
    p=curl(p,vec2(-.125,.068),.14,1.87+.09*sin(TAU*phase));
    p=curl(p,vec2(.155,-.04),.106,-2.45+.1*cos(TAU*phase));
    p=curl(p,vec2(.005,-.12),.073,1.57);
    p=curl(p,vec2(-.27,.145),.053,-2.8);
    p=curl(p,vec2(.078,.115),.083,2.25);
    vec2 q=p+.125*(vec2(fbm2(p*9.),fbm2(p*9.+44.))-.5);
    float a=.863-length((q+vec2(.044,-.013))*vec2(2.3,3.55))+.88*(fbm2(q*6.+7.)-.48)+.23*uOpen;
    return vec2(smoothstep(.035,.09,a),56.+526.*max(a,0.)+177.*fbm2(q*18.)+65.*fbm2(q*62.));
}
vec3 scene(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=macro?vec3(-.123,.39,.53):vec3(0.,.85,.94);
    vec3 dir=normalize((macro?vec3(-.123,0.,.153):vec3(0.,0.,.035))-eye);
    vec3 ray=normalize(dir*1.44+vec3(uv.x,0.,0.)+vec3(0.,-dir.z,dir.y)*uv.y);
    vec2 travel=ray.xz/(-ray.y);
    vec2 p=eye.xz+(eye.y-level)*travel;
    float depth=level-heightAt(p);
    vec3 light=normalize(uLightMode==2?vec3(.9,.19,-.3):uLightMode==3?vec3(.12,.47,-.95):vec3(-.75,.58,-.58));
    vec3 col;
    if(depth<.003){
        vec2 s=p;
        float y=max(.0005,-depth);
        s-=travel*y;
        for(int i=0;i<5;i++){
            y=max(0.,heightAt(s)-level);
            s=mix(s,p-y*travel,.59);
        }
        if(y>.00001){
            vec4 m=mixRoad(s);
            float e=macro?.00052:.00088;
            vec2 g=vec2(heightAt(s+vec2(e,0))-heightAt(s-vec2(e,0)),heightAt(s+vec2(0,e))-heightAt(s-vec2(0,e)))/(2.*e);
            vec3 n=normalize(vec3(-g.x,1.,-g.y));
            float wet=1.-smoothstep(.001,.014,y+.018*(fbm2(s*6.)-.5));
            float edge=abs(s.x-.97*s.y+.78)+.018*(fbm2(s*33.)-.5);
            float paint=(1.-smoothstep(.043,.047,edge))*smoothstep(.41,.55,fbm2(s*34.)+.24*m.y-.12*m.w);
            vec3 base=mix(vec3(.021,.023,.026)+m.y*(.018+.073*m.z*m.z)*vec3(1.,.96,.92),vec3(.65,.355,.04),paint);
            float ao=.36+.64*smoothstep(-.0017,.001,m.x);
            float vis=1.;
            for(int i=1;i<=3;i++){
                float d=.002*float(i*i);
                vis=min(vis,smoothstep(-.21,.28,(level+y+d*light.y-heightAt(s+light.xz*d))/d));
            }
            float lam=max(dot(n,light),0.)*vis;
            col=base*ao*(.36*vec3(.75,.86,1.)+1.23*lam)*(1.-.75*wet)*(.63+.72*m.w);
            vec3 r=reflect(ray,n);
            float gloss=pow(max(0.,dot(r,light)),mix(12.,87.,wet));
            col+=ao*(.009*max(r.y,0.)*vec3(.6,.8,1.)+(.027+.36*wet)*gloss*vis+.049*wet*wet*pow(max(0.,r.y),4.)*vec3(.58,.77,1.));
            float shade=smoothstep(-.33,.33,s.x+.45*s.y+.17*fbm2(s*6.));
            return col*mix(vec3(1.19,1.07,.94),vec3(.55,.65,.78),shade);
        }
    }
    depth=max(depth,0.);
    vec2 slope=rain(p,vec2(-.21,.015),.67)+rain(p,vec2(.14,.105),1.06)
              +rain(p,vec2(.24,-.122),2.2)+rain(p,vec2(-.067,-.14),.05)+rain(p,vec2(-.08,.16),1.84);
    vec2 e=vec2(.002,0.);
    slope+=.024*(vec2(fbm2(p*23.),fbm2(p*21.+33.))-.5);
    slope+=exp(-depth*780.)*32.*vec2(heightAt(p+e)-heightAt(p-e),heightAt(p+e.yx)-heightAt(p-e.yx));
    vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
    vec2 oil=film(p-.003*slope);
    float mu=clamp(dot(-ray,n),.01,1.);
    vec3 ir=airyThinFilmReflectance(mu,oil.y);
    ir=max(vec3(.001),mix(vec3(dot(ir,vec3(.333))),ir,1.58));
    vec3 F=mix(airyThinFilmReflectance(mu,0.),ir,oil.x*smoothstep(.0004,.003,depth));
    vec3 under=refract(ray,n,1./1.333);
    vec4 bed=mixRoad(p+under.xz*depth/(-under.y));
    vec3 refl=sky(reflect(ray,n))*(uLightMode==3?1.6:uLightMode==2?.65:1.);
    return F*refl+(.004+.014*bed.y*bed.z)*exp(-depth*vec3(69.,56.,45.));
}
void main(){
    phase=fract(uTime/3.);
    level=.004*clamp(uOpen,0.,1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 j=vec2(.23,.21);
    vec3 x=.5*(scene((uv+j)/uResolution.y)+scene((uv-j)/uResolution.y));
    x=clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(x+.001,vec3(1./2.2)),1.);
}
