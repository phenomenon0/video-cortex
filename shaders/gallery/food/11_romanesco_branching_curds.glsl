#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// Material IDs
const int MAT_BENCH = 0;
const int MAT_CURD  = 1;
const int MAT_LEAF  = 2;
const int MAT_CORE  = 3;

// ----------------------------------------------------------------------------
// Hash & Procedural Noise (Hoskins hash-without-sine)
// ----------------------------------------------------------------------------

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    const mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec3(11.3, 5.7, 8.1);
        a *= 0.5;
    }
    return v;
}
// Romanesco branching curds | Brassica oleracea var. botrytis
// Inigo Quilez rounded cone and tetrahedral gradient, Narkowicz filmic curve.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-11-romanesco-branching-curds
const float GA=2.39996323, TAU=6.283185307;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
vec3 radial(float a){return vec3(sin(a),0.,cos(a));}
const vec3 Y=vec3(0,1,0);
vec3 eye,ray,L,N,attr,local;
float depth,pixel,cut,entry,owner;
vec3 cutNormal;
int material;
void recordHit(float t,vec3 n,int m,vec3 a,vec3 q){
    if(t<depth){
        depth=t; N=n; material=m; attr=a; local=q;
    }
}
float sphere(vec3 offset,float r){
    float b=dot(offset,ray);
    vec3 h=offset-b*ray;
    float d=r*r-dot(h,h);
    return d<0.?100.:-b-sqrt(max(d,0.));
}
float cone(vec3 p,float h,float tip){
    float b=(1.-tip)/h, a=sqrt(1.-b*b);
    vec2 q=vec2(length(p.xz),p.y);
    float k=dot(q,vec2(-b,a));
    if(k<0.)return length(q)-1.;
    if(k>a*h)return length(q-vec2(0,h))-tip;
    return dot(q,vec2(a,b))-1.;
}
// Two crossing families of logarithmic spirals shrink with the growing tip.
float lobes(vec3 p){
    float s=max(.12,length(p-vec3(0,2.18,0)));
    float a=atan(p.z,p.x+1e-7),b=log(s)*2.12;
    vec2 z=vec2(5.*a+3.*b,3.*a-5.*b);
    vec2 w=.5+.5*cos(z);
    return w.x*w.y*smoothstep(-.32,.42,p.y)*(1.-smoothstep(1.7,2.04,p.y));
}
float bud(vec3 q){
    return cone(q,1.94,.109)-(.295-.115*q.y)*lobes(q);
}
void shoot(vec3 base,vec3 axis,float r,float h,float tip,vec3 pigment,bool small){
    float rad=r*(1.+h+tip)*.5;
    float start=sphere(eye-base-axis*(rad-r),rad+.13*r);
    if(start>=depth)return;
    if(start>=entry && start<cut)start=cut;
    vec3 x=normalize(cross(axis,vec3(.13,.03,1)));
    mat3 frame=mat3(x,axis,cross(x,axis));
    vec3 o=((eye-base)+start*ray)*frame/r,d=ray*frame;
    float t=0.,eps=min(.017,.16*pixel/r);
    for(int k=0;k<52;k++){
        vec3 q=o+t*d;
        float f=small?bud(q):cone(q,h,tip);
        if(f<eps){
            if(start+t*r>=entry && start+t*r<cut){t=(cut-start)/r; o+=t*d; start=cut;t=0.;continue;}
            if(start==cut && t==0. && f<0.){
                recordHit(start,cutNormal,MAT_CORE,pigment,q);
            }else{
                vec2 e=vec2(1,-1)*max(.003,eps*2.);
                vec3 g=vec3(0);
                for(int j=0;j<4;j++){
                    vec3 v=j==0?e.xyy:j==1?e.yyx:j==2?e.yxy:e.xxx;
                    g+=sign(v)*(small?bud(q+v):cone(q+v,h,tip));
                }
                pigment.z=small?lobes(q):0.;
                recordHit(start+t*r,frame*normalize(g+Y*1.e-8),MAT_CURD,pigment,q);
            }
            return;
        }
        t+=f*(small?.53:.91);
        if(t>h+2.6||start+t*r>=depth)break;
    }
}
void branch(float i,out vec3 root,out vec3 axis,out float r,out float seed){
    seed=hash12(vec2(i,42.));
    float s=.935*exp(-.036*i);
    vec3 v=radial(i*GA+.26+.054*(seed-.5));
    float a=.14+.73*s+.13*(seed-.5);
    axis=cos(a)*Y+sin(a)*v;
    r=.323*s*(.91+.18*hash12(vec2(i,7.)));
    vec3 apex=v*s+Y*(1.395-s*(.305+.415*s)+.23*r*(seed-.5));
    root=apex-axis*1.91*r;
    if(i==85.){root=vec3(0,1.326,0);axis=normalize(vec3(.055,1.,.06));r=.044;}
}
void head(){
    entry=100.;cut=0.;cutNormal=Y;
    if(uOpen>0.){
        float a=.15+1.48*sat(uOpen);
        entry=0.;cut=100.;
        for(int j=0;j<2;j++){
            vec3 wall=j==0?vec3(cos(.15),0,-sin(.15)):vec3(-cos(a),0,sin(a));
            float d=dot(ray,wall),t=-dot(eye,wall)/(abs(d)<1e-7?1e-7:d);
            if(d>0.)entry=max(entry,t);
            else if(t<cut){cut=t;cutNormal=wall;}
        }
    }
    // The lower stalk is sectioned at bench height by the floor depth test.
    shoot(vec3(0,.232,0),Y,.31,3.52,.073,vec3(-1),false);
    owner=-1.;
    for(int k=0;k<86;k++){
        float i=float(k),r,seed;vec3 p,u;
        branch(i,p,u,r,seed);

        vec3 foot=Y*max(.22,p.y-.62*r);
        vec3 stalk=p-foot;
        shoot(foot,normalize(stalk),.62*r,length(stalk)/(.62*r),.86,vec3(-1),false);
        if(uOpen>0.){
            // Trim lateral branches whose entire stalk lies in the removed sector.
            float a=.15+1.48*sat(uOpen);
            if(min(dot(p.xz,vec2(cos(.15),-sin(.15))),dot(p.xz,vec2(-cos(a),sin(a))))>.63*r)continue;
        }
        if(sphere(eye-p-u*(.66*r),1.90*r)>depth)continue;
        float before=depth;
        shoot(p,u,.69*r,2.76,.045,vec3(.15,seed,0),false);
        vec3 x=normalize(cross(u,Y)),z=cross(x,u);
        for(int j=0;j<53;j++){
            float id=float(j),s=exp(-.047*id),a=id*GA+seed*TAU;
            vec3 outDir=x*cos(a)+z*sin(a);
            float v=hash12(vec2(i,id));
            vec3 b=p+r*((1.91-1.84*s)*u+.625*s*outDir);
            vec3 ax=normalize(u+(.49+.14*v)*outDir);
            shoot(b,ax,r*s*(.381+.063*v),1.94,.109,vec3(1.-s,.64*seed+.36*v,0),true);
        }
        if(depth<before)owner=i;
    }
}
// Leaf bases enter the stalk, swept blade margins cup the curd.
float blade(vec3 p,float id,out vec3 uv){
    float len=.912+.148*hash12(vec2(id,6));
    float u=clamp((p.x-.10)/len,0.,1.);
    float z=p.z-.1*sin(id*7.)*u*u;
    float w=.068*(1.-u)+.26*sin(3.14159*pow(max(.00001,u),1.44));
    w*=1.+.14*sin(u*24.+id+3.*z)+.062*sin(54.*u+id);
    float f=min(1.1,abs(z)/(.118+.68*w));
    float rib=exp(-sq(z/(.055-.042*u)));
    float y=.112-.04*sin(u*3.)+(.361+.235*hash12(vec2(id,33)))*u*u*u;
    y+=f*f*u*(.093+.058*sin(22.*u+id+z*10.))+.28*u*z*sin(id*17.)+.03*u*sin(id+z*11.);
    float ven=abs(fract(7.*u-abs(z)*(2.2+2.*u)+.23*sin(u*15.+id)+.38*z)-.5);
    y+=.009*u*sin(39.*z+id+22.*u)+.005*exp(-sq(ven*12.));
    uv=vec3(u,z,rib);
    return max(max(.1-p.x,p.x-.1-len),max(abs(z)-w,abs(p.y-y)-.006-.031*rib*(1.-u)));
}
void leaves(){
    for(int k=0;k<8;k++){
        float i=float(k),a=GA*i+.78;
        vec3 v=radial(a);
        mat3 frame=mat3(v,Y,cross(v,Y));
        vec3 o=eye*frame,d=ray*frame,uv;
        vec3 safeD=mix(d,vec3(1.e-7),lessThan(abs(d),vec3(1.e-7)));
        vec3 l=(vec3(.09,.0,-.43)-o)/safeD,h=(vec3(1.43,.80,.43)-o)/safeD;
        vec3 lo=min(l,h),hi=max(l,h);
        float t=max(lo.x,max(lo.y,lo.z)),end=min(depth,min(hi.x,min(hi.y,hi.z)));
        for(int j=0;j<165&&t<end;j++){
            vec3 q=o+d*t;
            float f=blade(q,i,uv);
            if(f<.00045){
                vec3 g=vec3(0),tmp;
                vec2 e=vec2(.001,-.001);
                for(int m=0;m<4;m++){
                    vec3 b=m==0?e.xyy:m==1?e.yyx:m==2?e.yxy:e.xxx;
                    g+=sign(b)*blade(q+b,i,tmp);
                }
                recordHit(t,frame*normalize(g+Y*1.e-8),MAT_LEAF,uv,vec3(i,q.yz));
                break;
            }
            t+=f*.31;
        }
    }
}
vec2 shade(vec3 p){
    float sh=1.,oc=0.;
    for(int k=0;k<86;k++){
        float r,s;vec3 a,u;
        branch(float(k),a,u,r,s);
        for(int j=0;j<3;j++){
            float f=float(j);
            vec3 v=a+u*r*(.14+.65*f)-p;
            float radius=r*(1.01-.34*f);
            float h=dot(v,L);
            sh=min(sh,1.-smoothstep(.0,.95,h/r)*sat(.5+(radius-length(v-L*h))/(.48*abs(h)+.001)));
            oc+=sat(.62+.38*dot(v/max(.00001,length(v)),N))*sq(radius/max(radius,length(v)));
        }
    }
    // Resolve shadows between siblings on the same spire.
    if(material==MAT_CURD && owner>=0. && owner<85. && attr.x>=0.){
        float r,seed;vec3 root,u;
        branch(owner,root,u,r,seed);
        vec3 x=normalize(cross(u,Y)),z=cross(x,u);
        for(int j=0;j<53;j++){
            float id=float(j),s=exp(-.047*id),a=id*GA+seed*TAU;
            vec3 outDir=x*cos(a)+z*sin(a);
            float v=hash12(vec2(owner,id));
            vec3 b=root+r*((1.91-1.84*s)*u+.625*s*outDir);
            vec3 ax=normalize(u+(.49+.14*v)*outDir);
            float radius=r*s*(.381+.063*v);
            vec3 delta=(b-p)/radius+ax*.62;
            float h=dot(delta,L);
            float block=smoothstep(.0,.85,h)*sat(.5+(.77-length(delta-L*h))/(.48*abs(h)+.08));
            sh=min(sh,1.-.86*block);
            oc+=.45*sat(.52+.48*dot(delta/max(.00001,length(delta)),N))/max(1.,dot(delta,delta));
        }
    }
    return vec2(sh,exp(-.54*oc));
}
vec3 render(vec2 uv){
    float phase=TAU*fract(uTime/3.),a=.735+.347*sin(phase),e=.944+.213*cos(phase);
    vec3 view=radial(a)*cos(e)+Y*sin(e),right=radial(a+1.570796);
    vec3 target=uCamMode==1?vec3(.39,.978,.45):vec3(0,.465,0);
    eye=target+5.*view;
    float span=uCamMode==1?.84:2.48;
    pixel=span/uResolution.y;
    ray=normalize(-5.*view+span*(uv.x*right+uv.y*cross(view,right)));
    depth=-eye.y/ray.y; material=MAT_BENCH; N=Y;attr=local=vec3(0);
    head();leaves();
    vec3 p=eye+depth*ray;
    L=normalize(uLightMode==2?vec3(-.65,.21,.78):uLightMode==3?vec3(-.8,.46,-.73):vec3(-.69,.87,.34));
    vec2 vis=shade(p);
    float sh=vis.x,ao=vis.y,noise=fbm3(p*8.),fine=vnoise(p*145.);
    if(material==MAT_BENCH){
        float r=length(p.xz);
        // Diffuse occlusion under the raised leaf blades.
        for(int i=0;i<8;i++){
            vec3 v=radial(GA*float(i)+.78);
            vec3 q=p-v*clamp(dot(v,p),.2,.89);
            sh*=1.-.48*exp(-dot(q,q)*15.);
        }
        vec3 tile=vec3(.047,.054,.052)*(.57+.68*noise+.23*fine+.2*vnoise(p*43.));
        return tile*(.18+.82*sh)*mix(.08,1.,smoothstep(.38,1.52,r))*exp(-.095*dot(p+L,p+L));
    }
    vec3 base;
    if(material==MAT_LEAF){
        float vein=abs(fract(7.*attr.x-abs(attr.y)*(2.2+2.*attr.x)+.23*sin(attr.x*15.+local.x)+.38*attr.y)-.5);
        base=mix(vec3(.042,.134,.075)*(.46+1.14*noise+.26*fine),vec3(.38,.54,.18),.41*attr.z+.14*exp(-sq(vein*26.)));
        ao*=.48+.52*smoothstep(.6,1.15,length(p.xz));
    }else if(material==MAT_CORE||attr.x<0.){
        float fiber=vnoise(vec3(p.xz*83./(.85+p.y),p.y*13.));
        base=mix(vec3(.82,.81,.53),vec3(.52,.69,.23),sat(length(p.xz)))*(.87+.27*fiber);
        if(material==MAT_CORE){
            ao=.41+.59*ao;
            sh=.45+.55*sh;
        }
    }
    else{
        float tip=sat(.32*attr.x+.31*local.y+.18*attr.z+.26*attr.y);
        base=mix(vec3(.132,.303,.029),vec3(.76,.89,.284),tip);
        base*=.76+.26*noise+.18*fine;
    }
    // Small, irregular, tightly packed surface granules in object space.
    vec3 cells=mat3(.8,.6,0.,-.48,.64,.6,.36,-.48,.8)*p*157.+.88*noise+.34*fine;
    vec3 delta=vec3(2.);
    float best=9.;
    for(int k=0;k<8;k++){
        vec3 id=floor(cells)+vec3(k&1,(k>>1)&1,k>>2);
        vec3 q=cells-id-.79*(vec3(hash13(id),hash13(id+29.),hash13(id-17.))-.5);
        float f=dot(q,q);
        if(f<best){best=f;delta=q;}
    }
    float bump=material==MAT_CURD?.45:.13;
    N=normalize(N+bump*(delta-dot(delta,N)*N)*(1.-smoothstep(.27,1.,pixel*173.)));
    base*=1.+bump*(.095-.37*best);
    float nl=dot(N,L),rim=max(0.,dot(N,normalize(vec3(.6,.5,-.74))));
    float gloss=pow(max(0.,dot(N,normalize(L-ray))),30.);
    vec3 ambient=vec3(.239,.279,.31)*(.72+.36*N.y);
    vec3 c=base*(ambient*ao+vec3(1.,.93,.77)*(.13+1.12*sh)*sat(.72*nl+.28)*(.4+.6*ao));
    if(material==MAT_CURD){
        float sun=sat(.5+.5*dot(L,normalize(p-vec3(0,.47,0))));
        c+=vec3(.17,.185,.036)*sun*ao*(.38+.62*attr.x);
        c*=.79+.21*smoothstep(-.18,1.05,local.y)+.10*attr.z;
    }
    c+=base*vec3(.62,.59,.38)*rim*rim*ao+.085*gloss*sh;
    return c;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 dx=vec2(.19,.29)/uResolution.y;
    vec3 c=vec3(0);
    for(int k=0;k<4;k++){
        c+=render(uv+dx);
        dx=vec2(dx.y,-dx.x);
    }
    c*=.25;
    c=pow(.0018+clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,.99),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
