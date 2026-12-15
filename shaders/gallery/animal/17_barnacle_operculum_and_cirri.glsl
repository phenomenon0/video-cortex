#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-17-barnacle-operculum-and-cirri
// Barnacle operculum and cirri (Thoracica — Balanomorph feeding mechanism)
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
// Hash & Procedural Noise (David Hoskins)
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    return mix(
        mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
        mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
        f.z
    );
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.03 + vec3(11.3, 19.7, 7.1);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Primitives & Operators (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Filmic curve above by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Megabalanus • in the surge
float phase,lift,spread,gape,px;
vec3 eye,right,up,target,key;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float rock(vec3 p){
    return p.y+.05+.24*max(0.,-.35-p.z)+.11*p.x
        -.24*(noise3(p*3.)-.5)-.095*(noise3(p*10.)-.5)-.032*(noise3(p*27.)-.5);
}
vec3 localValve(vec3 p){
    p.x=abs(p.x);
    vec2 pivot=vec2(.295,.466);
    p.xy=pivot+rot2(-.59*gape)*(p.xy-pivot);
    return p;
}
float joint(vec3 q){return q.z+.047+.30*q.x-.019*sin(21.*q.x);}
float rings(vec3 q){
    float k=joint(q);
    return length(vec2(q.x+.01,q.z+(k<0.?.26:-.24)) * vec2(1.,.77))+.011*noise3(q*24.);
}
vec2 lid(vec3 p){
    vec3 q=localValve(p);
    float k=joint(q),v=abs(q.z);
    float edge=.011+.005*sin(q.z*61.)+.002*sin(130.*q.z);
    float crest=.594-.41*q.x-.42*v*v+.052*smoothstep(.08,.30,-q.z);
    float seam=.022*exp(-sq(k/.012));
    float layer=.007*(noise3(vec3(80.*rings(q),2.,4.))-.5);
    float roof=crest-seam+layer;
    float d=smax(max(edge-q.x,length(q.xz*vec2(.98,.89))-.306),abs(q.y-roof)-.024,.011);
    d=max(d,length(p.xz*vec2(1.,.89))-.321);
    float lip=length(vec2(q.x-edge,(q.y-crest-.012)*.59))-.0145+.008*smoothstep(.21,.31,v);
    lip=smax(lip,v-.303,.013);
    return lip<d?vec2(lip,3.):vec2(d,2.);
}
// Plate sutures widen toward the worn crown. Growth tracks run from rim to foot.
vec4 plates(vec3 p){
    vec2 v=p.xz*vec2(1.,.89);
    float a=atan(v.y,v.x+1.e-7);
    float h=sat(p.y/.54);
    float sector=.95492966*(a+.11*sin(2.*a+.8)+.08*cos(3.*a)+.07*h)+.35;
    float s=abs(fract(sector)-.5);
    float wedge=1.-smoothstep(.025+.096*h,.047+.112*h,s);
    float crack=1.-smoothstep(.001,.022,s);
    float rib=noise3(vec3(10.*normalize(v+vec2(1.e-6,0.)),1.+.65*h));
    return vec4(wedge,crack,rib,a);
}
vec2 scene(vec3 p){
    vec2 v=p.xz*vec2(1.,.89);
    float r=length(v);
    float ground=p.y>.22?p.y-.18:rock(p);
    vec2 hit=vec2(ground,0.);
    if(r>.84 || p.y>.85)return vec2(min(ground,max(r-.78,p.y-.78)),0.);
    vec4 f=plates(p);
    float a=f.w,h=sat(p.y/.55);
    float chips=noise3(p*29.)-.5;
    float rim=.552+.039*cos(3.*a+.4)-.041*sin(a)+.05*(f.z-.5)-.047*f.y-.025*f.x+.019*chips;
    float radius=.653-.43*p.y+.045*exp(-max(p.y,0.)*14.)+.024*sin(3.*a+.65)
        +(.088*f.z-.044)*(1.-.5*f.x)-.017*f.x-.018*f.y+.014*chips;
    float cavity=.30+.022*h+.009*cos(4.*a);
    float wall=smax(smax(r-radius,p.y-rim,.018),min(cavity-r,p.y-.045),.014);
    if(wall<hit.x)hit=vec2(wall,1.);
    if(r<.48){
        // A continuous muscular sac supports the thorax and lines the wall.
        float fold=noise3(vec3(p.x*44.,(p.y-lift*.47*(1.-smoothstep(.135,.265,r)))*8.,p.z*39.));
        float height=.47*lift+.083;
        vec3 body=vec3(p.x,p.y-height,(p.z-.056)*.71);
        float trunk=length(vec3(body.x,max(body.y+.09,0.)*.85,body.z))-.111-.009*fold;
        vec2 base=vec2(abs(p.x)-.044,p.z-.071);
        float node=length(vec3(base.x,body.y,base.y*.62))-.048-.008*fold;
        trunk=smin(trunk,node,.037);
        float tier=clamp(floor((.114-p.z)/.045+.5),0.,2.);
        vec3 root=vec3(abs(p.x)-.029-tier*.017,body.y-.051,p.z-.114+tier*.045);
        trunk=smin(trunk,length(root*vec3(1.,.57,1.))-.018,.012);
        float lining=max(.285-r-.019*fold,p.y-.458+.038*p.z-.024*fold);
        float sac=smin(smin(trunk,p.y-.153,.083),lining,.05);
        sac=max(sac,r-.332);
        if(sac<hit.x)hit=vec2(sac,4.);
        vec2 valve=lid(p);
        if(valve.x<hit.x)hit=valve;
    }else hit.x=min(hit.x,r-.36);
    return hit;
}
float relief(vec3 p,float id){
    vec3 q=id>1.5&&id<3.5?localValve(p):p;
    if(id>3.5)q.y-=.47*lift*(1.-smoothstep(.135,.265,length(p.xz)));
    float grain=fbm3(q*86.);
    if(id<.5)return .016*fbm3(p*47.)+.005*grain;
    if(id>2.5)return .001*grain;
    float age;
    if(id>1.5)age=rings(q);
    else{
        vec4 f=plates(p);
        age=p.y+.052*f.z+.035*sin(f.w*4.)+.04*noise3(p*9.);
    }
    float lam=noise3(vec3(age*133.,2.,4.));
    return .005*grain+.0017*lam+.003*noise3(q*39.);
}
vec3 shade(vec3 p,float id){
    vec2 k=vec2(1.,-1.);
    vec3 n=vec3(0.),g=n;
    for(int i=0;i<4;i++){
        vec3 v=i==0?k.xyy:i==1?k.yyx:i==2?k.yxy:k.xxx;
        n+=v*scene(p+.001*v).x;
        g+=v*relief(p+.0017*v,id);
    }
    n=normalize(n+vec3(0.,1.e-8,0.));
    float ao=1.,sh=1.,t=.021;
    for(int i=0;i<34;i++){
        float d=scene(p+n*.01+key*t).x;
        sh=min(sh,9.*d/t);
        t+=clamp(d*.55,.009,.16);
        if(sh<=0.||t>1.35)break;
    }
    for(int i=1;i<=4;i++){
        float h=.012*float(i*i);
        ao-=.21*sat(1.-scene(p+n*h).x/h);
    }
    vec3 q=id>1.5&&id<3.5?localValve(p):p;
    if(id>3.5)q.y-=.47*lift*(1.-smoothstep(.135,.265,length(p.xz)));
    float grit=fbm3(q*55.),patina=fbm3(q*11.)+.27*(grit-.5);
    vec3 pigment;
    if(id<.5){
        pigment=mix(vec3(.014,.026,.033),vec3(.13,.128,.056),smoothstep(.43,.72,patina));
        pigment*=.42+1.1*grit;
    }else if(id<1.5){
        vec4 f=plates(p);
        float vein=noise3(vec3(normalize(p.xz+vec2(.0001))*25.,p.y*3.));
        float chalk=smoothstep(.32,.67,.48*f.z+.4*vein+.56*(patina-.5)+.31*f.x+.23*smoothstep(.38,.55,p.y));
        pigment=mix(vec3(.22,.052,.045),vec3(.86,.73,.56),chalk);
        pigment*=1.-.65*f.y;
        pigment=mix(vec3(.089,.076,.039),pigment,smoothstep(-.02,.21,p.y+.28*(patina-.5)));
    }else if(id<2.5){
        float ridge=noise3(vec3(rings(q)*80.,2.,4.));
        pigment=mix(vec3(.18,.071,.035),vec3(.81,.65,.42),sat(.51*ridge+patina-.17));
        pigment*=.38+.62*smoothstep(.0,.017,abs(joint(q)));
    }else if(id>3.5){
        pigment=mix(vec3(.065,.015,.016),vec3(.40,.105,.057),patina*smoothstep(.13,.56,p.y));
    }else pigment=mix(vec3(.135,.014,.022),vec3(.86,.22,.062),smoothstep(.48,.68,patina));
    pigment*=.44+1.12*grit;
    vec3 N=normalize(n-(g-dot(n,g)*n)/.0068);
    float diff=sat(dot(N,key)*.9+.10)*sat(sh);
    float spec=pow(sat(dot(N,normalize(key+eye))),id>2.5?85.:38.)*sat(sh);
    float sky=sat(dot(N,normalize(vec3(.25,.65,-.85))));
    vec3 color=pigment*(vec3(.095,.16,.21)*ao+vec3(1.15,1.02,.84)*diff+vec3(.19,.34,.40)*sky)*ao;
    color+=vec3(.92,1.,1.)*(spec*(id<.5?.063:.23)+pow(sky,12.)*(id<.5?.013:.051))*ao;
    return color;
}
// Orthographic ray coordinates, including distance toward the camera
vec3 project(vec3 p){p-=target;return vec3(dot(p,right),dot(p,up),dot(p,eye));}
void strand(vec2 uv,vec3 a,vec3 b,float radius,vec3 tint,float opacity,inout vec4 hit){
    vec2 d=b.xy-a.xy,w=uv-a.xy;
    float t=sat(dot(w,d)/max(1.e-10,dot(d,d)));
    vec2 v=w-t*d;
    float r=radius*(1.-(opacity>.8?.065:.68)*t);
    float dist=length(v);
    float alpha=sat((r-dist)/px+.5)*min(1.,2.*r/px);
    float z=mix(a.z,b.z,t)+sqrt(max(0.,r*r-dist*dist));
    if(alpha>0.&&z>hit.w){
        vec2 V=v/max(r,px);
        float normalZ=sqrt(max(0.,1.-dot(V,V)));
        float lit=sat(.31+dot(V,vec2(dot(key,right),dot(key,up)))*.6+.39*normalZ);
        tint+=vec3(.36,.31,.19)*smoothstep(.022,.30,tint.r)*pow(sat(.90*normalZ-.37*V.x+.28*V.y),22.)*opacity;
        hit.rgb=mix(hit.rgb,tint*(.44+1.25*lit),alpha*opacity);
        if(alpha*opacity>.6)hit.w=z;
    }
}
void fan(vec2 uv,inout vec4 hit){
    if(uv.y<-.63 || abs(uv.x)>1.)return;
    for(int i=0;i<12;i++){
        float side=i<6?-1.:1.;
        float j=float(i%6),tier=floor(j*.5),fork=mod(j,2.);
        float az=side*(.12+j*.233+.05*sin(1.7*j+side));

        vec3 transverse=vec3(cos(az),0.,sin(az));
        vec3 a=vec3(side*(.029+tier*.017),.083+.47*lift,.114-tier*.045);
        float len=.782-.053*tier-.021*fork+.012*sin(3.*j+side);
        float sway=sin(phase-.13*j+.12*side);
        vec3 start=project(a);
        for(int l=0;l<22;l++){
            float u=(float(l)+.5)/22.;
            float angle=mix(7.35*max(0.,u-.395),(.70+.16*tier)*u+1.16*u*u+.42*sway*spread*spread*spread-.84*(1.-spread)+.08*sin(8.*u+side+j*.3),spread)*smoothstep(.08,.37,u);
            vec3 dir=vec3(sin(az*spread*spread),0.,-cos(az*spread*spread));
            vec3 tangent=vec3(0,cos(angle),0)+dir*sin(angle);
            // Two rami diverge above each shared pedicle.
            tangent.x+=side*(fork-.5)*.125*smoothstep(.08,.18,u)*(1.-smoothstep(.26,.39,u));
            tangent=normalize(tangent);
            vec3 b=a+tangent*(len/22.);
            vec3 end=project(b);
            if(length(uv-start.xy)<.145){
                float h=(.0087*(1.-u)+.0013)*(1.+.07*sin(28.*u+j));
                vec3 tint=mix(vec3(.21,.049,.015),vec3(.75,.44,.19),u);
                tint*=.85+.13*sin(j*4.+u*3.+side);
                tint*=smoothstep(.485,.933,a.y)*.81+.09;
                if(u>.22){
                    float reach=.084*sin(PI*(u-.22)/.78)*(.38+.62*spread);
                    vec3 comb=dir*cos(angle)-vec3(0,sin(angle),0);
                    for(int m=0;m<8;m++){
                        float seed=hash13(vec3(j,side*float(l),float(m)));
                        float f=(float(m)+seed*.61)*.125;
                        vec3 root=mix(a,b,f);
                        vec3 tip=root+reach*(.71+.38*seed)*(comb*.59+transverse*(m%2==0?.53:-.53)+tangent*(.54+.12*sin(j+float(l)*.68)+.22*seed));
                        vec3 elbow=mix(root,tip,.5)+reach*.056*comb;
                        strand(uv,project(root),project(elbow),.00112,tint*1.77,.70,hit);
                        strand(uv,project(elbow),project(tip),.00078,tint*2.1,.66,hit);
                    }
                }
                strand(uv,start,end,h,tint,1.,hit);
                strand(uv,start,mix(start,end,.088),h*1.015,tint*.66,1.,hit);
            }
            a=b;start=end;
        }
    }
}
vec3 render(vec2 uv){
    vec3 ro=target+uv.x*right+uv.y*up+eye*2.;
    float t=0.,last=0.;
    vec4 hit=vec4(.009,.055,.068,-9.);
    for(int i=0;i<248;i++){
        vec3 p=ro-eye*t;
        vec2 d=scene(p);
        if(d.x<.00045){
            if(d.x<0.){
                for(int b=0;b<5;b++){
                    float mid=.5*(t+last);
                    if(scene(ro-eye*mid).x<0.)t=mid;else last=mid;
                }
                p=ro-eye*t;d=scene(p);
            }
            vec3 c=shade(p,d.y);
            float fog=smoothstep(2.48,3.94,t);
            if(d.y<.5)c*=.58;
            hit=vec4(mix(c,vec3(.009,.055,.068),fog),2.-t);
            break;
        }
        last=t;t+=d.x*.46;
        if(t>5.)break;
    }
    fan(uv,hit);
    // Diffuse light through the water beyond the ledge
    float depth=smoothstep(.38,1.95,-hit.w);
    vec2 w=uv+vec2(-.36*uv.y,0.);
    float rays=fbm3(vec3(w*vec2(4.8,1.65),6.5));
    hit.rgb*=1.+depth*(rays-.51)*1.36;
    hit.rgb+=vec3(.007,.038,.044)*depth*smoothstep(.31,1.,uv.y)*(.34+rays);
    return hit.rgb+vec3(.0015,.0025,.003);
}
void main(){
    phase=TAU*(mod(uTime,3.)/3.-.4);
    float beat=.5+.5*cos(phase);
    gape=mix(smoothstep(.02,.29,beat),1.,sat(uOpen));
    lift=smoothstep(.11,.51,beat);
    spread=smoothstep(.50,.98,beat);
    bool macro=uCamMode==1;
    target=macro?vec3(0,.578,0):vec3(.035,.399,-.035);
    eye=normalize(macro?vec3(-.53,1.21,.67):vec3(.51,.64,.92));
    right=normalize(cross(vec3(0,1,0),eye));up=cross(eye,right);
    key=normalize(uLightMode==2?vec3(-1,.16,.18):uLightMode==3?vec3(-.14,.46,-1):vec3(-.52,.89,.32));
    px=(macro?.84:1.89)/min(uResolution.x,uResolution.y);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    vec3 c=vec3(0.);
    for(int i=0;i<2;i++)c+=.5*render(uv+(float(i)-.5)*vec2(.53,.32)*px);
    c=pow(acesToneMap(c*.88),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
