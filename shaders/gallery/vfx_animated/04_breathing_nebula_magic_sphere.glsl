#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-animated-lib-04-breathing-nebula-magic-sphere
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

// ---------------------------------------------------------------------------
// Math, Hashes & Ultra-Crisp Multi-Octave Gyroid FBM
// ---------------------------------------------------------------------------
mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float sq(float x) { return x * x; }

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash31(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}

// Breathing nebula magic sphere, rebuilt from study 04.
// Drum distance follows Inigo Quilez. Original Hoskins-style hashes above and Narkowicz ACES fit below.
float T,B,px;
vec3 key;
float gauss(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
float angle(vec2 q){return atan(q.y,q.x+1e-7);}
float ridge(float d,float w){return 1.-smoothstep(w,w+px,abs(d));}
const vec3 amber=vec3(1.,.50,.15),ice=vec3(.18,.52,1.);
const mat3 tumble=mat3(.00,.80,.60,-.80,.36,-.48,-.60,-.48,.64);

// Different depths of the disk see the same sheared field. Fold crests
// scatter light while the dense side of each front absorbs the far arm.
// Thin stratified shock fronts cross the thicker diffuse spiral.
vec3 fronts(vec3 mid,vec3 d){
    mid.xy=rot2(.42)*mid.xy; d.xy=rot2(.42)*d.xy;
    mid.yz=rot2(.42)*mid.yz; d.yz=rot2(.42)*d.yz;
    vec3 outLight=vec3(0);
    for(int i=0;i<3;i++){
        float z=(float(i)-1.)*.092;
        vec2 q=(mid.xy+d.xy*((z-mid.z)/min(-.08,d.z)))/(1.+.115*B);
        vec2 wind=rot2(T)*q;
        q+=.038*rot2(-T)*sin(10.*wind.yx+sin(wind*16.+z*7.)+z*11.)*smoothstep(.02,.38,length(q));
        float r=length(q);
        q=rot2(T+1.95*log(r+.14)+.23*sin(T+5.*r))*q;
        vec3 p=vec3(q,z)*7.2+vec3(.3,4.,1.);
        p+=.95*sin(p.yzx+sin(p.zxy)+.23*cos(T));
        float a=.54,f=0.,fold=0.;
        for(int k=0;k<6;k++){
            float g=dot(sin(p),cos(p.yzx));
            f+=a*g;
            fold+=a*abs(g);
            p=tumble*p*2.04+.38*g+vec3(1.6,-3.4,.7);
            a*=.615;
        }
        float arm=(q.y+.096*f+.054*sin(8.*q.x))/(.088+.32*r);
        float mass=gauss(arm)*smoothstep(-.67,.61,f)*(1.-smoothstep(.41,.69,r));
        float lane=smoothstep(.13,.53,fold+.31*arm-.32);
        float ion=gauss((fold+.31*arm-.55)*7.);
        vec3 dye=mix(vec3(.32,.047,.74),vec3(.014,.68,.99),smoothstep(.31,.67,r+.17*f));
        dye=mix(dye,vec3(1.,.092,.25),smoothstep(.36,.92,f)*(1.-smoothstep(.2,.51,r)));
        dye=mix(dye,vec3(1.,.46,.12),1.-smoothstep(.06,.24,r));
        outLight*=exp(-mass*lane*4.);
        outLight+=dye*mass*(.39+ion*1.1+.78*gauss((arm+.27)*4.))*(1.-lane*.93);
    }
    return outLight;
}
vec3 cloud(vec3 n,vec3 rd){
    vec3 d=refract(rd,n,1./1.32);
    float halfLen=-dot(n,d);
    vec3 mid=n+halfLen*d;
    float trans=1.;
    vec3 sum=vec3(0);
    float dt=2.*halfLen/64.;
    mat2 turn=rot2(T);
    for(int i=0;i<64;i++){
        vec3 q=(mid+d*((float(i)-31.5)*dt))/(1.+.115*B);
        q.xy=rot2(.42)*q.xy;
        q.yz=rot2(.42)*q.yz;
        float r=length(q.xy), l=length(q);
        q.xy=turn*q.xy;
        q.xy=rot2(1.95*log(r+.14)+.23*sin(T+5.*r))*q.xy;
        vec3 p=q*5.8+vec3(.3,4.,1.);
        p+=.64*sin(p.yzx+sin(p.zxy)+.23*cos(T));
        float a=.56,f=0.;
        for(int k=0;k<6;k++){
            float g=dot(sin(p),cos(p.yzx));
            f+=a*g;
            p=tumble*p*2.08+.38*g+vec3(1.6,-3.4,.7);
            a*=.56;
        }
        float arm=q.y+.095*f+.052*sin(8.*q.x);
        float disk=gauss((q.z+.07*f)/.19)* (1.-smoothstep(.44,.80,l));
        float front=arm/(.044+.21*r);
        float gas=disk*gauss(front)*(.28+1.7*smoothstep(-.5,.8,f));
        float dust=gauss((front-.84)*2.)*disk*smoothstep(-.6,.2,f);
        vec3 tint=mix(vec3(.29,.054,.95),vec3(.015,.62,.97),smoothstep(.35,.71,r+.14*f));
        tint=mix(tint,vec3(1.,.115,.27),smoothstep(.0,.8,f)*(1.-smoothstep(.25,.58,r)));
        tint=mix(tint,vec3(1.,.53,.18),1.-smoothstep(.04,.28,r));
        float opacity=1.-exp(-dt*(gas*4.+dust*21.));
        sum+=trans*(tint*gas*(2.6+1.1*B)*(1.+gauss(front*5.))+vec3(1.,.49,.19)*gauss(l*10.)*7.)*dt;
        trans*=1.-opacity;
        if(trans<.02)break;
    }
    return sum*.45+fronts(mid,d)*(1.04+.23*B)+trans*vec3(.004,.007,.026);
}
float starfield(vec2 p,float scale){
    vec2 cell=p*scale;
    vec3 rnd=hash33(vec3(floor(cell),scale));
    vec2 v=fract(cell)-.5-(rnd.xy-.5)*.61;
    float s=clamp(px*scale*.55,.043,.105);
    return (1.-smoothstep(.16,.194,length(v)))*sq(sq(rnd.z))*gauss(length(v)/s)*sq(.05/s)*(.70+.29*sin(2.*T+6.*rnd.y));
}
vec3 crystal(vec3 n,vec3 rd,vec2 uv){
    vec3 col=cloud(n,rd);
    float r=length(uv);
    vec2 st=rot2(.12*sin(T))*uv/(1.+.028*B);
    col+=vec3(.64,.57,.84)*(starfield(st,14.)+starfield(st+3.,32.));
    float glow=1.+.4*B+.18*uOpen;
    col+=vec3(1.,.81,.46)*glow*(3.*gauss(r*28.)+.45*exp(-r*8.)+
      .46*(exp(-abs(uv.x)*290.)+exp(-abs(uv.y)*310.))*exp(-r*6.));
    vec3 R=reflect(rd,n);
    float F=pow(sat(1.+dot(rd,n)),5.);
    float window=smoothstep(.90,.99,R.y)*smoothstep(.13,.26,abs(R.x))*(1.-smoothstep(.12,.16,abs(R.z)));
    vec3 sky=ice*(.036+1.55*window)+vec3(.94,.76,1.)*3.*pow(sat(dot(R,key)),420.);
    col=col*(1.-F)+sky*(.24+F)+mix(ice,vec3(.61,.24,1.),.5+.5*n.y)*(.9*F+.25*gauss((r-.963)*55.));
    col+=ice*gauss((n.y+.93)*14.)*(.4+.16*B);
    return col;
}

// Circular orbits in tilted planes. Tangent-aligned kernels integrate
// the short shutter trail of each travelling grain.
vec3 orbit(vec2 uv,float tilt,float b,float radius,float dir){
    vec2 q=rot2(tilt)*uv;
    vec2 v=q/vec2(1,b);
    float r=length(v),theta=angle(v);
    if(abs(r-radius)>.36)return vec3(0);
    float a=theta-dir*T;
    float wake=.5+.5*cos(2.*a+dir+.7*sin(3.*a));
    float w=r-radius-.018*sin(3.*a)-.023*B;
    float grad=length(vec2(cos(theta),sin(theta)/b));
    float dist=w/grad;
    vec3 c=amber*(.36*gauss(dist/max(.002,px*.55))+.026*exp(-abs(dist)*86.))*sq(wake);
    for(int k=0;k<5;k++){
        float fk=float(k), count= k==0?3.:132.;
        float j=(a/TAU+.5)*count+fk*.274;
        vec3 h=hash33(vec3(mod(floor(j),count),fk,dir));
        float x=(fract(j)-.5-(h.x-.5)*.42)*TAU/count;
        float delta=(h.y-.5)*(k==0?.05:.34)*(.23+h.z);
        float at=theta-x;
        vec2 pos=(radius+.018*sin(3.*(at-dir*T))+.023*B+delta)*vec2(cos(at),b*sin(at));
        vec2 tangent=normalize(vec2(-sin(at),b*cos(at)));
        float y=dot(q-pos,vec2(-tangent.y,tangent.x));
        float s=max(px*.6,k==0?.009:.0036);
        float along=dot(q-pos,tangent);
        float amp=k==0?2.8:1.3*sq(h.z)*sq(.0036/s);
        float flash=.67+.33*sin(2.*T+TAU*h.y);
        c+=mix(amber,vec3(1.,.89,.65),h.x)*amp*flash*gauss(y/s)*gauss(along/(s*2.6))*(1.-smoothstep(.22,.29,abs(x)*count/TAU));
        if(k==0){
            vec2 g=abs(rot2(-tilt)*(q-pos));
            c+=amber*(.65*exp(-length(g)*37.)+.68*(exp(-g.x*280.-g.y*32.)+exp(-g.y*280.-g.x*32.)))*flash;
        }
    }
    return c*(1.-smoothstep(.27,.36,abs(r-radius)));
}

float drum(vec2 p,float R,float y,float h,float bevel){
    vec2 d=vec2(p.x-R,abs(p.y-y)-h)+bevel;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-bevel;
}
float altar(vec3 p){
    float a=angle(p.xz);
    vec2 q=vec2(length(p.xz),p.y);
    float d=drum(q,1.24,-.936,.086,.028);
    d=min(d,drum(q,1.165,-1.041,.032,.012));
    d=min(d,drum(q,1.08,-1.091,.026,.011));
    float flutes=.047*sqrt(.51+.5*cos(24.*a));
    q.x+=flutes-.16*sq(clamp((q.y+1.41)/.46,-1.,1.));
    return min(d,drum(q,.936,-1.54,.5,.025));
}
vec3 stage(vec3 ro,vec3 rd,vec3 C){
    vec3 p=ro+rd*((-3.-ro.z)/rd.z);
    float x=abs(p.x);
    float bay=abs(x-1.74);
    float arch=max(bay-.39,length(vec2(bay+.39,max(p.y-.18,0.)))-.78);
    vec3 c=vec3(.004,.006,.014)+ice*(.009+.068*smoothstep(-1.4,1.6,p.y))*(1.-smoothstep(-.04,.04,arch));
    c+=ice*.04*gauss((arch-.11)*27.);
    c+=ice*.028*gauss((x-2.29)*12.);
    c+=ice*(uLightMode==3?.21:.023)*gauss(x*.8);
    float shaft=p.x/(3.4-p.y);
    c+=vec3(.39,.46,1.)*(.034*gauss((shaft+.29)*13.)+.015*gauss((shaft+.17)*50.)+.03*gauss((shaft-.23)*26.))*smoothstep(-1.,2.,p.y);
    float base=p.y+.93;
    c*=.54+.46*smoothstep(-.08,.04,base);
    c+=ice*.038*gauss((base+.25-.05*x*x)*28.);
    c+=ice*.021*gauss((base+.52-.064*x*x)*18.);
    c+=amber*starfield(p.xy*.34+.013*vec2(cos(T),sin(T)),9.)*.18;
    float t=(-.85-ro.y)/rd.y;
    p=ro+t*rd;
    if(abs(p.x)>1.26||p.z< -1.26)return c;
    t=max(t,(1.26-ro.z)/rd.z);
    for(int i=0;i<104;i++){
        p=ro+t*rd;
        float h=altar(p);
        if(h<.00045){
            vec2 e=vec2(.001,0);
            vec3 n=normalize(vec3(altar(p+e.xyy)-altar(p-e.xyy),altar(p+e.yxy)-altar(p-e.yxy),altar(p+e.yyx)-altar(p-e.yyx)));
            float r=length(p.xz),a=angle(p.xz);
            float grit=vnoise3(p*142.);
            float m=vnoise3(p*8.+vnoise3(p*17.))+.43*grit;
            n=normalize(n+.095*(vec3(grit,vnoise3(p*93.),vnoise3(p*110.))-.5));
            float metal=max(ridge(p.y+.937,.004),max(ridge(r-1.14,.014)*sat(n.y)*step(-.88,p.y),ridge(p.y+1.085,.023)));
            float petal=abs(fract(a*32./TAU+.5)-.5)*2.;
            float scroll=abs(p.y+.938)+.052*petal*petal;
            metal=max(metal,ridge(scroll-.045,.002)*smoothstep(1.20,1.23,r));
            metal=max(metal,ridge(r-.94-.131*petal,.021)*sat(n.y)*step(-.88,p.y));
            float ao=.32+.68*sat(altar(p+n*.12)/.12);
            vec3 L=normalize(C-p);
            float diff=sat(dot(n,L));
            vec3 R=reflect(rd,n);
            vec3 light=ice*(.26+sat(dot(n,key)))+vec3(.62,.44,1.)*diff*(1.+.4*B);
            c=vec3(.045,.047,.059)*light*(.22+m)*ao;
            c+=mix(ice,vec3(.67,.13,.59),smoothstep(.34,.81,r))*sat(n.y)*gauss(r*1.85)*(.86+.29*B);
            c+=ice*sat(n.y)*gauss((r-.47-.06*B)*17.)*(.13+.09*sin(3.*a-T));
            c+=amber*metal*.84*(.14+.67*sat(dot(n,key))+1.6*pow(sat(dot(R,key)),12.))*(.3+m);
            c+=ice*.26*pow(sat(dot(R,key)),32.);
            return c;
        }
        t+=h*.58;
        if(p.z< -1.26)break;
    }
    return c;
}
void main(){
    T=TAU*fract(uTime/3.);
    B=sin(T);
    key=normalize(uLightMode==2?vec3(1,.2,.14):uLightMode==3?vec3(.3,.46,-1):vec3(-.65,.8,.28));
    float radius=1.+.029*B;
    vec3 C=vec3(0,.34+.074*B,0);
    vec3 rd=normalize(vec3(0,-.102,-1)),up=vec3(0,-rd.z,rd.y);
    px=max(4.91/uResolution.x,3.68/uResolution.y);
    if(uCamMode==1)px*=.405;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==0)uv.y-=C.y*up.y;
    vec3 ro=C+vec3(uv.x,0,0)+uv.y*up-rd*5.;
    float r=length(uv);
    vec3 col=vec3(0);
    if(r>radius-px){
        // Integrate the foreshortened metal inlay over the pixel footprint.
        if(abs(ro.y+5.*rd.y+.846)<.17 && abs(ro.x)<1.26){
            for(int j=0;j<6;j++){
                float u=(float(j)+.5)/6.;
                col+=stage(ro+px*((u-.5)*up+vec3(fract(u*5.)-.5,0,0)),rd,C)/6.;
            }
        }else col=stage(ro,rd,C);
    }
    if(r<radius){
        vec3 n=normalize(vec3(uv.x,0,0)+up*uv.y-rd*sqrt(max(0.,radius*radius-r*r)));
        col=mix(col,crystal(n,rd,uv/radius),smoothstep(0.,px,radius-r));
    }

    col+=ice*.095*exp(-abs(r-radius)*6.)*(1.+.37*B);
    if(r>=radius|| (rot2(.29)*uv).y<0.)col+=orbit(uv,.29,.36,1.65,1.);
    if(r>=radius|| (rot2(-.34)*uv).y<0.)col+=orbit(uv,-.34,.31,1.95,-1.);
    if(uLightMode==1)col=vec3(dot(col,vec3(.21,.72,.07))*.6+.007);
    col=max(col,vec3(.003));
    col=col*(2.51*col+.03)/(col*(2.43*col+.59)+.14);
    fragColor=vec4(pow(min(col,vec3(.967)),vec3(.454545)),1.);
}
