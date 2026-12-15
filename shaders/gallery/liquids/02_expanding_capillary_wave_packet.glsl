#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-02-expanding-capillary-wave-packet
// Dispersing capillary packet in a shallow sunlit pool above sand and submerged pebbles.
// uResolution in framebuffer pixels. Optional uTime in seconds; zero shows an intermediate stage.
precision highp float;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

vec2 hash2(vec2 p) {
    return vec2(hash(p),hash(p+vec2(52.4,17.8)));
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float gauss(float v) { return exp(-v*v); }

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float pixel() { return 2.0/min(uResolution.x,uResolution.y); }

vec2 screen() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }

precision highp int;
uniform int uLightMode, uCamMode;
uniform float uOpen;
const float TAU=6.2831853;
float age,clockAngle;
vec3 sun;
float sq(float x){return x*x;}
// 12 cm per scene unit. Second order expansion of the gravity-capillary
// dispersion relation about k=58, integrated against a Gaussian spectrum.
vec3 train(float r,float a){
    float k=58.,g=9.81/.12,b=.000073/(.12*.12*.12);
    float w=sqrt(k*(g+b*k*k)), v=(g+3.*b*k*k)/(2.*w);
    float t=a*.235;
    float chirp=(3.*b*k-v*v)/w*100.*t;
    float R=sqrt(r*r+.0004), dr=r/R;
    float d=R-v*t, inv=1./(1.+chirp*chirp);
    float env=exp(-50.*d*d*inv)*sqrt(sqrt(inv));
    float ph=k*R-w*t-.5*atan(chirp)+50.*d*d*chirp*inv;
    float A=.00348*env*exp(-.24*t)*smoothstep(0.,.24,a)
           *(1.-smoothstep(2.58,3.3,a))*inversesqrt(sqrt(.0676+R*R));
    float f=k+100.*d*chirp*inv, l=-100.*d*inv-.5*R/(.0676+R*R);
    float c=cos(ph),s=sin(ph);
    float dl=-100.*inv+.5*(R*R-.0676)/sq(.0676+R*R);
    float dy=l*c-f*s, ddy=(l*l-f*f+dl)*c-(2.*l*f+100.*chirp*inv)*s;
    return A*vec3(c,dr*dy,dr*dr*ddy+.0004*dy/(R*R*R));
}
vec3 packet(float r){
    vec3 h=train(r,age);
    if(age<.3) h+=train(r,age+3.);
    return h;
}
// Small oblique wavelets from the breeze
vec3 surface(vec2 p){
    vec3 h=vec3(0);
    for(int i=0;i<7;i++){
        float j=float(i);
        vec2 k=rot(.97*sin(4.4*j)+.6)*vec2(5.+j*j*1.21,0);
        float ph=dot(p,k)-clockAngle*(3.+j)+j*7.;
        h+=vec3(cos(ph),-k*sin(ph))*(.019/(length(k)*(1.+j*.31)));
    }
    vec3 wave=packet(length(p));
    return h+vec3(wave.x,wave.y*p/max(.0001,length(p)));
}
vec3 sky(vec3 r){
    vec2 a=r.xy+vec2(.08,-.45);
    float tree=fbm(a*13.+4.);
    float gap=smoothstep(.51,.65,r.y+.68*(tree-.5)-.25*r.x);
    vec3 c=mix(vec3(.045,.11,.08)*(.4+tree),vec3(1.64,3.42,5.1)*(.45+1.4*tree)*(1.35-.85*r.y),gap);
    c+=vec3(2.9,2.6,1.95)*gauss((r.y-.72+.24*r.x+.28*(tree-.5))/.084);
    float d=length(r-sun);
    c+=vec3(1.,.78,.44)*(2.*gauss(d/.17)+58.*gauss(d/.049));
    return c;
}
// Project each buried ellipsoid along the refracted view and sunlight.
// Test neighbours to keep both silhouettes and shadows continuous.
void gravel(vec2 p,vec3 V,vec3 L,float scale,float density,inout float top,
            inout vec3 albedo,inout vec3 N,inout float shade){
    vec2 q=p*scale;
    vec2 base=floor(q);
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 id=base+vec2(x,y);
        float seed=hash(id+scale);
        if(seed>density)continue;
        float bar=noise2((id+.5)*2.9/scale+2.);
        if(seed>density*(.08+.92*smoothstep(.21,.75,bar)))continue;
        vec2 h=hash2(id+12.5);
        vec2 d=q-id-.23-.54*h;
        float rad=.095+.295*sq(hash(id-7.3));
        if(dot(d,d)>3.7*rad*rad)continue;
        mat2 R=rot(seed*31.);
        vec3 axes=rad*vec3(1.,.31+.36*h.x,.55+.4*h.y);
        vec3 o=vec3(R*d,.18*rad)/axes;
        vec3 l=vec3(R*L.xz,L.y)/axes;
        float m=length(o+l*max(0.,-dot(o,l))/dot(l,l));
        shade=min(shade,(.14+.86*smoothstep(.86,1.25,m))*(.35+.65*smoothstep(.78,1.53,length(o))));
        vec3 v=vec3(R*V.xz,V.y)/axes;
        float b=dot(o,v),aa=dot(v,v),disc=b*b-aa*(dot(o,o)-1.);
        if(disc<=0.)continue;
        float t=(-b+sqrt(disc))/aa;
        if(t*V.y<=top*scale)continue;
        top=t*V.y/scale;
        vec3 n=(o+v*t)/axes;
        N=normalize(vec3(transpose(R)*n.xy,n.z).xzy);
        float color=hash(id+51.2);
        albedo=mix(vec3(.035,.049,.052),vec3(.41,.29,.16),color*color);
        if(h.x>.78)albedo=mix(vec3(.16,.16,.13),vec3(.64,.58,.43),color);
    }
}
vec3 bed(vec2 p,vec3 V,out float depth){
    vec3 L=-refract(-sun,vec3(0,1,0),.75);
    float bar=fbm(p*2.2+2.);
    float grain=.52*noise2(rot(.71)*p*268.)+.48*noise2(p*584.);
    grain=mix(grain,.5,smoothstep(.002,.011,length(fwidth(p))));
    vec3 col=mix(vec3(.107,.075,.041),vec3(.49,.362,.239),bar)*(.37+1.26*grain);
    float shade=1.,top=0.;
    vec3 n=vec3(0,1,0);
    gravel(p,V,L,22.,.49,top,col,n,shade);
    gravel(p,V,L,4.2,.55,top,col,n,shade);
    if(top>0.){
        vec2 pos=p+top*V.xz/V.y;
        float rock=fbm(pos*78.);
        col*=.24+1.44*rock;
        col+=.084*gauss((rock-.68)/.06);
        shade=mix(shade,1.,smoothstep(.0,.009,top));
    }
    depth=.21-top;
    vec2 entry=p+top*V.xz/V.y+depth*L.xz/L.y;
    vec3 h=packet(length(entry));
    float focus=clamp(1./max(.25,1.+.29*depth*h.z),.42,3.);
    float leaves=fbm(entry*1.75+vec2(4.1,1.2));
    float shaft=smoothstep(.36,.704,leaves);
    return col*(vec3(.094,.172,.212)*(.25+.75*n.y)*(.4+.6*shade)+vec3(1.32,1.1,.93)*focus*shaft*shade*max(0.,dot(n,L)));
}
vec3 sampleWater(vec2 uv){
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.33,0,.713):vec3(.065,0,.141);
    vec3 f=normalize(vec3(0,-.555,-.832));
    vec3 eye=target-f*4.1;
    vec3 ray=normalize(f+(macro?.098:.244)*vec3(uv.x,-f.z*uv.y,f.y*uv.y));
    vec3 p=eye-ray*(eye.y/ray.y);
    for(int i=0;i<3;i++){
        vec3 h=surface(p.xz);
        p+=ray*clamp((h.x-p.y)/min(-.17,ray.y-dot(ray.xz,h.yz)),-.014,.014);
    }
    vec2 slope=surface(p.xz).yz;
    vec3 n=normalize(vec3(-slope.x,1.,-slope.y));
    vec3 V=-refract(ray,n,.7502);
    vec2 bottom=p.xz-(.21+p.y)*V.xz/V.y;
    float depth;
    vec3 bottomLight=bed(bottom,V,depth);
    vec3 tr=exp(-vec3(4.2,1.76,1.14)*depth/V.y);
    vec3 water=bottomLight*tr+vec3(.004,.032,.045)*(1.-tr);
    float F=.0204+.9796*pow(1.-clamp(dot(n,-ray),0.,1.),5.);
    vec3 c=mix(water,sky(reflect(ray,n)),F);
    // ACES fit by Krzysztof Narkowicz
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    age=mod(uTime+.31,3.);
    clockAngle=TAU*fract(uTime/3.);
    sun=normalize(vec3(-.195,.628,-.8));
    if(uLightMode==2)sun=normalize(vec3(.91,.34,-.29));
    if(uLightMode==3)sun=normalize(vec3(.16,.43,-.92));
    vec3 c=vec3(0);
    for(int j=0;j<4;j++){
        vec2 offset=vec2(float(j%2),float(j/2))-.5;
        c+=.25*sampleWater(screen()+offset*pixel()*.52);
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
