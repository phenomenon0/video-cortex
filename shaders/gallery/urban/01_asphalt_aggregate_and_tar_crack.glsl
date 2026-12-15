#version 300 es
// Asphalt aggregate and tar crack | urban-lib-01-asphalt-aggregate-and-tar-crack
// Hoskins hashes, Narkowicz ACES fit, Worley cells. See credit.md and THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Slab Geometry
// ============================================================================
const vec3 SLAB_HALF = vec3(1.08, 0.19, 0.82); // 2.16 x 0.38 x 1.64 core-cut slab



// ============================================================================
// Hash & Procedural Noise
// ============================================================================
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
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
        p = rot * p * 2.03 + vec2(13.7, 7.3);
        a *= 0.5;
    }
    return v;
}

// ============================================================================
// Saw plane and worn surface sample the same rock population.
vec2 rock(vec3 q){
    vec3 b=floor(q), f=q-b;
    float a=8.,d=8.,id=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
        vec3 g=vec3(i,j,k), r=hash33(b+g);
        vec3 v=g+.08+.84*r-f;
        float l=dot(v,v);
        if(l<a){d=a;a=l;id=fract(dot(r,vec3(17,31,7)));}
        else d=min(d,l);
    }
    return vec2(sqrt(d)-sqrt(a),id);
}
float sq(float x){return x*x;}
float path(float z){
    return .76*z+.081*sin(6.*z+.3)+.145*(vnoise2(vec2(6.*z,12.))-.5)
        +.048*(vnoise2(vec2(17.*z,4.))-.5);
}
float branch(vec2 q){
    float s=q.x+.10;
    return abs(q.y+.04+.42*s+.07*(vnoise2(vec2(s*9.,11.))-.5)
           +.024*(vnoise2(vec2(38.*s,3.))-.5))+.8*max(-s,0.);
}
// Return height above saw datum, exposed mineral, lithology and seal fraction.
vec4 surface(vec3 p,bool wall){
    vec2 q=p.xz;
    vec2 uv=wall?vec2(p.x+p.z,p.y):q;
    float grit=vnoise2(uv*176.);
    vec3 r=p*vec3(17.,22.,17.);
    r+=.104*(vec3(vnoise2(uv*51.),vnoise2(uv*55.+7.),grit)-.5);
    vec2 a=rock(r+8.7), b=rock(r*2.61+44.);
    float big=smoothstep(.105,.25,a.x+.08*(grit-.5))*smoothstep(.13,.34,a.y);
    float chip=smoothstep(.08,.29,b.x);
    float exposed=max(big,chip*.83);
    float id=big>chip*.78?a.y:b.y;
    if(wall)return vec4(0.,exposed,id,0.);
    float h=.009*max(big*(.56+.44*a.y),.57*chip)+.0023*(grit-.5)*(1.-.64*big)+.004*(vnoise2(q*8.)-.5);
    h-=.011*(1.-smoothstep(.0,.012,min(1.08-abs(p.x),.82-abs(p.z))));
    float gap=branch(q)+.004*(grit-.5);
    h-=.019*(1.-smoothstep(.003,.017,gap))*(1.-smoothstep(.28,.70,q.x));
    float s=q.y, x=q.x-path(s);
    float w=.078+.107*clamp(uOpen,0.,1.)+.052*(vnoise2(vec2(s*7.,15.))-.5);
    float t=abs(x)/w;
    float bank=abs(x)-w+.019*(vnoise2(q*38.)-.5)+.006*big;
    float seal=1.-smoothstep(-.011,.006,bank);
    float dome=.011+(.013+.014*clamp(uOpen,0.,1.))*(1.-min(t*t,1.))
        -.004*exp(-sq(t*3.1))+.003*(vnoise2(q*17.)-.5)
        +.00075*(vnoise2(vec2(x*80.,s*16.))-.5)+.00042*(vnoise2(q*61.)-.5);
    return vec4(mix(h,dome,seal),exposed,id,seal);
}
vec3 aces(vec3 c){return clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);}
vec3 render(vec2 uv){
    vec3 V=normalize(vec3(.39,1.15,1.36));
    vec3 right=normalize(cross(vec3(0,1,0),V));
    vec3 O=vec3(0,.19,0)+V*4.+(uv.x*right+uv.y*cross(V,right))*(uCamMode==1?.60:2.14);
    if(uCamMode==1)O.y+=.195;
    float phase=6.2831853*fract(uTime/3.);
    float sweep=sin(phase-2.68);
    vec3 lamp=vec3(-.64+1.85*sweep,1.91+.44*cos(phase-2.68),-1.53);
    if(uLightMode==2)lamp=vec3(-2.2,.83,.62+sweep);
    if(uLightMode==3)lamp=vec3(sweep,.99,-2.9);
    vec3 lo=(O-vec3(1.08,.43,.82))/V,hi=(O+vec3(1.08,0,.82))/V;
    float enter=max(lo.x,max(lo.y,lo.z)),leave=min(hi.x,min(hi.y,hi.z));
    vec3 p=O-enter*V;
    bool wall=false;
    vec4 m=vec4(0.);
    if(enter<=leave){
        float t=enter,prev=t;
        for(int i=0;i<64;i++){
            p=O-t*V;
            m=surface(vec3(p.x,.38,p.z),false);
            float d=p.y-.38-m.x;
            if(d<=.00018){
                wall=i==0;
                if(!wall){
                    for(int j=0;j<5;j++){
                        float mid=.5*(t+prev);
                        vec3 a=O-mid*V;
                        if(a.y>.38+surface(vec3(a.x,.38,a.z),false).x)prev=mid;else t=mid;
                    }
                    p=O-t*V;
                }
                break;
            }
            prev=t;
            t+=min(d*.88,.006);
            if(t>leave)break;
        }
        enter=t;
    }
    if(enter>leave){
        p=O-V*(O.y/V.y);
        vec2 edge=abs(p.xz)-SLAB_HALF.xz;
        float dist=length(max(edge,0.));
        float sh=1.;
        for(int i=0;i<48;i++){
            float y=.38*float(i+1)/48.;
            vec2 q=p.xz+(lamp.xz-p.xz)*y/lamp.y;
            vec2 v=abs(q)-SLAB_HALF.xz;
            sh=min(sh,smoothstep(-.32*y-.012,.32*y+.012,max(v.x,v.y)));
        }
        float grain=fbm2(p.xz*33.)-.5;
        return vec3(.163,.161,.155)*(.39+.61*sh)*(.2+.8*smoothstep(0.,.19,dist))*(1.+.25*grain);
    }
    vec3 N;
    vec2 q=p.xz;
    vec2 st=q;
    if(wall){
        N=lo.x>lo.z?vec3(1,0,0):vec3(0,0,1);
        m=surface(p,true);
        st=vec2(p.x+p.z,p.y);
        float depth=max(0.,.38-p.y);
        float x=p.x-path(p.z)+.041*(vnoise2(st*17.)-.5)*smoothstep(0.,.06,depth);
        float width=(.022+.05*clamp(uOpen,0.,1.))*(1.-smoothstep(.04,.31,depth));
        m.w=1.-smoothstep(width,width+.004,abs(x));
        if(depth<.056){
            float cap=surface(vec3(p.x,.38,p.z),false).w;
            m.w=mix(cap,m.w,smoothstep(0.,.056,depth));
        }
    }else{
        vec3 a=vec3(q.x,.38,q.y);
        m=surface(a,false);
        vec3 e=vec3(.00145,0,0);
        float dx=surface(a+e,false).x-surface(a-e,false).x;
        float dz=surface(a+e.zyx,false).x-surface(a-e.zyx,false).x;
        N=normalize(vec3(-dx,2.*e.x,-dz));
    }
    float sand=vnoise2(st*351.), grit=vnoise2(st*153.);
    float fine=vnoise2(st*616.);
    float dust=vnoise2(st*854.);
    float stone=m.y;
    float pockets=(1.-stone)*smoothstep(.48,.81,grit);
    float scale=vnoise2(st*21.);
    float wear=smoothstep(.19,.84,scale+.13*grit);
    float id=hash11(m.z*189.);
    vec3 mineral=mix(vec3(.042,.047,.053),vec3(.225,.207,.18),id*id);
    if(id>.94)mineral=vec3(.31,.308,.29);
    vec3 binder=vec3(.028,.029,.031);
    vec3 base=mix(binder,mineral,stone*(wall?.97:.41+.43*wear));
    base*=.26+.47*sand+.39*grit+.42*fine+.24*dust;
    float ao=wall?.47+.53*smoothstep(0.,.16,p.y):.48+.52*smoothstep(-.002,.008,m.x);
    ao*=1.-.69*pockets*(1.-m.w);
    if(!wall){
        float shade=1.;
        vec3 dir=normalize(lamp-p);
        for(int j=1;j<=4;j++){
            float t=.003*float(j*j);
            vec2 a=q+t*dir.xz;
            float h=surface(vec3(a.x,.38,a.y),false).x;
            shade=min(shade,smoothstep(-.28,.28,(m.x+.001+t*dir.y-h)/t));
        }
        ao*=.6+.4*shade;
    }
    N=normalize(N+(vec3(sand,grit,vnoise2(st*228.))-.5)*(.52-.32*stone)*(1.-.97*m.w));
    vec3 L=normalize(lamp-p),R=reflect(-V,N);
    // Finite inspection lamp, aimed down across the repair.
    float field=exp(-sq((p.x-lamp.x*.60)/.89)-sq((p.z+.28)/1.5));
    float light=max(dot(N,L),0.)*(.53+1.16*field);
    vec3 H=normalize(L+V);
    float spec=pow(max(dot(H,N),0.),36.+60.*stone);
    vec3 c=base*(vec3(.42,.49,.59)+vec3(1.45,1.32,1.15)*light+max(0.,dot(N,normalize(vec3(-1,1,2))))*.46);
    c+=vec3(.104)*spec*light;
    vec3 delta=R-L;
    float box=exp(-sq(delta.x/.137)-sq(delta.z/.124)-sq(delta.y/.36));
    float sky=smoothstep(-.12,.95,R.y)*(.42+.58*smoothstep(-.42,-.03,R.x));
    float strip=exp(-sq((R.x+.39+.08*p.x)/.061)-sq((R.z+.69)/.36));
    float rim=exp(-sq((R.x+.71)/.11)-sq((R.y-.51)/.38));
    vec3 tar=vec3(.006,.006,.007)+vec3(.012,.016,.021)*sky
        +vec3(.155,.184,.235)*strip+vec3(.66,.65,.64)*box+vec3(.21,.26,.32)*rim;
    float fresnel=pow(clamp(1.-dot(V,N),0.,1.),5.);
    tar*=.78+.19*fine+.22*grit+.9*fresnel;
    if(wall)tar=mix(tar*.35+vec3(.012,.011,.01)*sand,binder,.14);
    c=mix(c,tar,m.w);
    return c*ao;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 offset=vec2(.27,-.19)/uResolution.y;
    vec3 c=.5*(render(uv+offset)+render(uv-offset));
    c=aces(c*(.82-.24*dot(uv,uv)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(max(c,vec3(.0004)),vec3(1./2.2)),1.);
}
