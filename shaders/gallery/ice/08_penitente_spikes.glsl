#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-08-penitente-spikes
// High-altitude penitente field, looking obliquely across eroded ice blades.
// uResolution is the viewport size in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
out vec4 fragColor;

// A smooth shoulder preserves separation between the brightest ice facets.
vec4 resolveSnow(vec3 rgb) {
    vec3 high = max(rgb - .82, vec3(0));
    rgb = min(rgb, vec3(.82)) + .17 * (1.0 - exp(-high / .17));
    if (uLightMode == 1) rgb = vec3(dot(rgb, vec3(.2126,.7152,.0722)));
    return vec4(rgb, 1);
}

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}
vec2 sceneCoord() {
    return (2.0*gl_FragCoord.xy-uResolution)/max(1.0,min(uResolution.x,uResolution.y));
}

float fbm(vec2 p) {
    mat2 twist = mat2(1.68,1.20,-1.20,1.68);
    float sum = 0.0, amplitude = .53;
    for(int i=0;i<4;i++) {
        sum += amplitude*noise2(p);
        p = twist*p+vec2(3.2,7.1);
        amplitude *= .5;
    }
    return sum;
}
mat2 rotate2(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}

uniform float uTime;
uniform float uOpen;
// Height in coordinates sheared towards the prevailing solar direction.
vec2 bed(vec3 p){return p.xy+vec2(.26,-.066)*p.z+
    vec2(.125,.087)*(noise2(vec2(p.x*.74+p.y*2.9,p.z*2.55))-.5)+
    vec2(.016,-.009)*(noise2(vec2(p.x*6.6+p.y*17.,p.z*9.1+p.y*4.))-.5)+
    vec2(.057,-.047)*(noise2(vec2(p.x*2.2-p.y*6.6,p.z*5.3))-.5);}
float snow(vec2 p){
    vec2 q=vec2(p.x+.25*p.y,p.y);
    float drift=noise2(q*.39);
    float cut=noise2(q*vec2(1.22,1.56)+31.);
    float notch=noise2(q*vec2(2.6,3.9));
    float x=q.x*.84+1.6*drift+.33*cut+.085*notch;
    float r=abs(fract(x)-.5)*2.;
    float core=1.-sqrt(r*r+.00085);
    float h=.13+1.54*smoothstep(.27,.89,cut)+.54*notch+.58*noise2(q*.72+17.);
    return .07+.42*drift+.15*cut+h*core*(.16+.84*core);
}
float gap(vec3 p){return p.z-snow(bed(p));}
float trace(vec3 o,vec3 v){
    float t=0.,lo=0.;
    for(int i=0;i<620;i++){
        float d=gap(o+t*v);
        if(d<0.){
            for(int j=0;j<9;j++){
                float m=.5*(lo+t);
                if(gap(o+m*v)<0.) t=m; else lo=m;
            }
            return t;
        }
        lo=t;
        t+=min(.055+.006*t,.005+d*.039+.0007*t);
        if(t>38.||o.z+t*v.z>3.60)break;
    }
    return 100.;
}
float visibility(vec3 p,vec3 l){
    float a=1.,t=.018;
    for(int i=0;i<190;i++){
        vec3 q=p+l*t;
        if(q.z>3.60)break;
        float g=gap(q);
        a=min(a,smoothstep(-.028-.095*t,.028+.095*t,g));
        if(a<.001)break;
        t+=min(.034+.004*t,.007+.034*max(g,0.)+.005*t);
    }
    return a;
}
float ridge(vec2 p){
    float f=0.,w=.52;
    for(int i=0;i<7;i++){
        f+=w*abs(2.*noise2(p)-1.);
        p=mat2(1.83,1.,-1.,1.83)*p+5.;
        w*=.53;
    }
    return f;
}
vec3 vista(vec3 v,vec3 l){
    vec2 uv=v.xz/v.y;
    float x=uv.x,y=uv.y;
    vec3 col=mix(vec3(.79,.88,.95),vec3(.085,.31,.56),smoothstep(-.08,.39,y));
    col+=.075*smoothstep(.53,.77,fbm(uv*vec2(5.,38.)));
    for(int i=0;i<2;i++){
        float j=float(i);
        float b=.24-.12*j-abs(x+.36-j*.87)*.44+.08*j*x;
        float crest=max(.064,b)+.13*ridge(vec2(6.*x,2.+j))-.038;
        if(y>crest)continue;
        float z=crest-y;
        vec2 q=vec2(x*10.+y*3.,y*5.+j*13.);
        float r=ridge(q);
        float slope=(ridge(q+vec2(.013,0))-r)*13.;
        float snowline=smoothstep(.39,.49,r+.17*slope-.99*z+.12-.083*j);
        vec3 rock=mix(vec3(.18,.18,.23),vec3(.86,.91,.97),snowline);
        rock*=.60+.58*clamp(slope*(-l.x)+.57*l.z,0.,1.);
        col=mix(rock,vec3(.64,.76,.87),.51-.15*j+.25*(1.-smoothstep(-.09,.16,y)));
    }
    return col;
}
float pores(vec3 p){
    float k=floor(p.z),f=p.z-k;
    vec2 q=p.xy+k*vec2(13.,7.);
    return mix(noise2(q),noise2(q+vec2(13.,7.)),f*f*(3.-2.*f));
}
float detail(vec3 p){
    vec3 q=p*vec3(10.,12.,7.);
    float r=pores(q);
    return .009*r+.0035*pores(q*2.6+r)+.001*pores(q*6.3)+.00043*pores(q*16.2);
}
vec3 normal(vec3 p,float e){
    vec2 k=vec2(1,-1);
    vec3 n=vec3(0),bump=vec3(0);
    for(int i=0;i<4;i++){
        vec3 a=i==0?k.xyy:i==1?k.yyx:i==2?k.yxy:k.xxx;
        vec3 s=p+a*e;
        n+=a*gap(s);
        bump+=a*detail(s);
    }
    n=normalize(n);
    bump-=n*dot(n,bump);
    return normalize(n-bump*(.43/e));
}
vec4 sampleField(vec2 uv){
    float phase=6.2831853*fract(uTime/3.);
    float a=.74+1.04*cos(phase-.84);
    float el=.66+.29*sin(phase);
    if(uLightMode==2)el=.20;
    if(uLightMode==3)a=1.39+.38*cos(phase);
    vec3 l=vec3(-cos(a)*cos(el),sin(a)*cos(el),sin(el));

    if(uCamMode==1)uv=uv*.4+vec2(-.31,-.09);
    vec3 o=vec3(.41,-2.53,3.13);
    vec3 v=normalize(vec3(uv.x*.52,1.,-.249+.52*uv.y));
    float t=trace(o,v);
    if(t>40.)return resolveSnow(vista(v,l));
    vec3 p=o+t*v;
    float e=max(.0013,t*.62/uResolution.y*(uCamMode==1?.4:1.));
    vec3 n=normal(p,e);
    float vis=visibility(p+n*.009,l);
    float sun=max(dot(n,l),0.);
    float sky=.5+.5*n.z;
    float exposed=smoothstep(.31,2.25,p.z);
    float ao=0.;
    for(int i=0;i<6;i++){
        vec2 d=vec2(cos(float(i)*2.4),sin(float(i)*2.4));
        float r=.11+.105*float(i);
        ao+=clamp((snow(bed(p)+r*d)-p.z)/r,0.,2.)/12.;
    }
    vec3 ice=mix(vec3(.115,.32,.48),vec3(.58,.72,.86),.68*sky+.32*exposed);
    ice*=(.61+.34*exposed)*(1.-.57*ao);
    ice+=vec3(.81,.695,.568)*vis*(.13+.87*sun);
    ice+=vec3(.058,.086,.099)*exposed*(1.-sun);
    float grit=pores(p*257.);
    float rim=1.-max(0.,-dot(v,n));
    float frost=pores(p*vec3(3.,3.,4.));
    float thin=smoothstep(-.35,.1,gap(p-.085*n));
    ice+=vec3(.072,.107,.124)*thin*exposed;
    ice*=.85+.123*grit+.138*frost;
    ice+=vec3(.08,.111,.12)*rim*rim*(.2+.8*exposed);
    ice+=vec3(.18,.126,.076)*vis*pow(max(0.,dot(n,normalize(l-v))),19.);

    ice=mix(ice,vec3(.74,.83,.92),1.-exp(-.057*max(t-4.,0.)));
    return resolveSnow(ice);
}

void main(){
    vec2 d=vec2(.44,-.31)/max(1.,min(uResolution.x,uResolution.y));
    fragColor=.5*(sampleField(sceneCoord()+d)+sampleField(sceneCoord()-d));
}
