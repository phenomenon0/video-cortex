#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Frost teal ice nova spikes | cel-shaded VFX
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_stylized-lib-05-frost-teal-ice-nova-spikes
// David Hoskins hashes and Krzysztof Narkowicz filmic fit, see THIRD_PARTY_NOTICES.md.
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

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(11.3, 7.1);
        a *= 0.5;
    }
    return v;
}

float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
vec2 dir(float a){return vec2(cos(a),sin(a));}
float seg(vec2 v,vec2 d){return length(v-d*sat(dot(d,v)/max(.00001,dot(d,d))));}
vec3 O,D,L,U,R;
float nearT,farT,runner;
vec3 front,back,second;
void cut(vec3 p,vec3 v,vec3 n,float b){
    float a=dot(v,n);
    float t=(b-dot(p,n))/(abs(a)<1e-7?(a<0.?-1e-7:1e-7):a);
    if(a<0.){
        if(t>runner){second=t>nearT?front:n;runner=min(nearT,t);}
        if(t>nearT){nearT=t;front=n;}
    }else if(t<farT){farT=t;back=n;}
}
float contour,depth,edge,thick,alt,seed,occ,halo,px;
vec3 normal,rear,local;
void ice(vec3 base,vec3 axis,float w,float roll,float id,bool loose){
    float h=length(axis);
    vec3 Y=axis/h,X=normalize(cross(Y,vec3(.01,.0,1.))),Z=cross(X,Y);
    mat3 M=mat3(X*cos(roll)+Z*sin(roll),Y,Z*cos(roll)-X*sin(roll));
    vec3 p=(O-base)*M,v=D*M;
    float m=dot(v.xz,v.xz);
    float s=-dot(v.xz,p.xz)/max(m,1e-12);
    float b=length(p.xz+s*v.xz);
    if(b>w*1.6)return;
    if(length(cross(O-base-axis*.5,D))>h*.51+1.6*w)return;
    nearT=-1e4;farT=1e4;runner=-1e4;
    second=front=back=vec3(0,1,0);
    cut(p,v,vec3(0,-1,0),0.);
    vec2 a=vec2(1,0);
    for(int i=0;i<6;i++){
        float slope=w/h;
        float bevel=(1.65+.84*a.x+.23*a.y)*slope;
        cut(p,v,vec3(a.x,loose? -2.1*slope:.21*slope,a.y),loose?0.:w);
        cut(p,v,vec3(a.x,bevel,a.y),h*bevel);
        a=mat2(.5,.8660254,-.8660254,.5)*a;
    }
    if(nearT<farT && nearT<depth){
        depth=nearT;normal=M*normalize(front);rear=M*normalize(back);
        // Convert ray interval differences into projected distances to facet edges.
        vec3 grad=front/min(-1e-7,dot(v,front));
        edge=(nearT-runner)/max(.001,length(grad-second/min(-1e-7,dot(v,second))));
        contour=(farT-nearT)/max(.001,length(grad-back/max(1e-7,dot(v,back))));
        thick=farT-nearT;local=p+nearT*v;alt=local.y/h;seed=id;
    }
}
vec3 render(vec2 samplePos){
    float t=fract(uTime/3.),o=sat(uOpen);
    float wave=smoothstep(.055,.39,t)*(1.-smoothstep(.54,.96,t));
    float power=uLightMode==1?0.:.35+wave;
    float pitch=uCamMode==2?1.38:uCamMode==1?.25:.43;
    float yaw=uCamMode==1?.54:.0;
    D=vec3(-sin(yaw)*cos(pitch),-sin(pitch),-cos(yaw)*cos(pitch));
    R=vec3(cos(yaw),0,-sin(yaw));U=cross(R,D);
    px=(uCamMode==1?2.48:uCamMode==2?7.4:5.15)/uResolution.y*(1.+.13*o);
    vec2 uv=(samplePos-.5*uResolution)*px;
    O=vec3(0,uCamMode==2?.25:1.08,0)+R*uv.x+U*uv.y-12.*D;
    L=normalize(uLightMode==3?vec3(.2,.65,-1):uLightMode==2?vec3(1,.32,.2):vec3(-.75,1,.36));
    float floorT=-O.y/D.y;
    depth=floorT;occ=1.;halo=0.;
    vec2 g=(O+D*depth).xz;
    // Outward freeze delay reverses on release. Roots stay embedded.
    for(int i=0;i<41;i++){
        float j=float(i),f=hash11(j+3.1),q=hash11(j+25.8);
        float a=j*2.39996+.34*q;
        vec2 e=dir(a);
        float r=i==0?0.:i<12?.38+.39*q:i<24?.9+.45*q:1.35+.52*q;
        float size=i==0?3.64:i<12?1.7+1.34*f:i<24?1.12+1.08*f:.44+.64*f;
        float tilt=i==0?.055:i<12?.29+.55*q:i<24?.82+.46*q: .52+.47*q;
        float delay=.078*r+.035*q;
        float grow=smoothstep(.02+delay,.28+delay,t)*(1.-smoothstep(.72-delay,.99-delay,t));
        float h=size*(.42+.58*grow+.13*o);
        float w=size*(.082+.059*hash11(j+9.5))*(.72+.28*grow);
        vec3 base=vec3(e.x*r,-.082,e.y*r);
        vec3 axis=vec3(e.x*sin(tilt),cos(tilt),e.y*sin(tilt))*h;
        ice(base,axis,w,4.1*j+.32,j,false);
        vec2 tip=axis.xz-L.xz*max(0.,axis.y-.082)/L.y;
        float d=seg(g-base.xz,tip);
        occ=min(occ,smoothstep(.25*w,1.55*w+.018,d));
        halo+=.055*exp(-5.*seg(vec2(dot(O-base,R),dot(O-base,U)),vec2(dot(axis,R),dot(axis,U))));
    }
    vec3 glint=vec3(0);
    float solid=depth;
    for(int i=0;i<44;i++){
        float j=float(i)+77.,k=hash11(j),a=j*2.4;
        float life=sat((t-.14-.2*hash11(j+.24))/(.43+.24*k));
        float sz=(.024+.19*sq(hash11(j+9.)))*sin(3.14159265*life);
        if(sz<.0001)continue;
        vec2 e=dir(a)*(1.68+life*(.92+.66*hash11(j+.5)));
        vec3 c=vec3(e.x,.08+4.*life*(1.-life)*(1.+1.39*k),e.y);
        vec3 axis=normalize(vec3(sin(a+life*5.),cos(a+life*5.),.45))*sz*1.56;
        ice(c-.5*axis,axis,.31*sz,a+life*4.,j,true);
        vec2 z=abs(vec2(dot(c-O,R),dot(c-O,U)));
        if(i%4==0 && dot(c-O,D)<solid+.1)
            glint+=vec3(.5,1,1)*power*exp(-36.*length(z))*smoothstep(.0,.06,sz)*(1.+4.*exp(-280.*min(z.x,z.y)));
    }
    float r=length(g);
    float fog=fbm2(g*1.65);
    float ang=atan(g.y,g.x+1e-7);
    // Broken ice crust. The two closest nuclei define each fracture.
    vec2 cell=g*2.45+fog*.21;
    float first=10.,nextD=10.,tone=0.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 k=floor(cell)+vec2(x,y);
        vec2 q=k+.15+.7*vec2(hash12(k),hash12(k+37.))-cell;
        float d=dot(q,q);
        nextD=min(nextD,max(first,d));
        if(d<first){first=d;tone=hash12(k+81.);}
    }
    float seam=abs(fract(18./6.2831853*ang+.48*fbm2(g*3.))-.5)*r;
    float frost=1.-smoothstep(1.03,1.46,r-.78*fog-.55*tone-.24*wave);
    float gap=exp(-seam*65.);
    float crack=exp(-28.*(nextD-first));
    float dust=fbm2(g*12.);
    vec3 col=vec3(.007,.012,.031)*(.42+fog+.52*dust);
    col+=vec3(.006,.043,.105)*exp(-.18*r*r)*(.3+fog);
    col+=frost*vec3(.045,.22,.31)*(.07+tone*tone)*(.35+dust)*(1.-crack);
    col*=.14+.86*occ;
    float pulse=exp(-sq((r-1.-1.75*wave)/.29));
    col+=power*vec3(.028,.61,.79)*(gap*(.18+pulse)+frost*crack*.33)*exp(-sq((r-1.5)/1.54));
    col+=power*vec3(.004,.034,.064)*pulse*(.15+dust);
    // Radial light concentrated at the fracture origins.
    float spokes=pow(abs(sin(14.*ang+fog*3.)),12.);
    col+=power*vec3(.064,1.1,.96)*exp(-sq((r-1.13)/.48))*(.16+spokes+.6*crack);
    if(depth<floorT){
        vec3 P=O+D*depth;
        float key=dot(normal,L),rim=1.+dot(normal,D);
        float bounce=dot(rear,L);
        vec2 st=vec2(local.x+.61*local.z,local.y);
        float tex=fbm2(st*vec2(22,3)+seed);
        float hair=fbm2(st*vec2(115,5)+seed);
        float zone=alt+.19*tex+.76*local.x-.32*local.z;
        float band=smoothstep(.575,.59,zone);
        float fire=smoothstep(.39,.41,key);
        float path=exp(-3.7*thick);
        float flake=smoothstep(.56,.62,hair+.17*tex);
        col=mix(vec3(.003,.012,.066),vec3(.0,.285,.33),.07+.85*band);
        col*=.34+1.1*max(key,0.);
        col+=vec3(.008,.3,.44)*(.24+max(0.,bounce))*path;
        col+=vec3(.35,.77,.88)*fire*(.08+.97*alt*alt);
        col+=vec3(.28,.74,.78)*sq(rim)+vec3(.68,1.,1.)*smoothstep(.73,.99,alt);
        col*=.56+.76*tex+.15*hair;
        // Cleavage flashes, longitudinal veils and an illuminated freeze front.
        float vein=abs(fract((.56+.66*hash11(seed+3.))*st.y
            +(hash11(seed+6.)*4.-2.3)*st.x+seed*.37+.18*fbm2(st*8.))-.5);
        float slash=(1.-smoothstep(.003,.017,vein))*smoothstep(.38,.74,tex);
        col+=vec3(.24,.71,.79)*(slash*.67+flake*(.04+.28*path));
        col+=vec3(.0,.92,.76)*power*exp(-3.1*max(P.y,0.))*(.07+path+.24*flake);
        col+=power*vec3(.04,.4,.46)*exp(-sq((zone-wave*1.6+.22)/.11));
        col*=smoothstep(-.055,.26,P.y);
        float line=1.-smoothstep(.002,.002+px*1.26,edge);
        col=mix(col,vec3(.74,1.35,1.52),line*(.32+.68*tex));
        col=mix(vec3(.002,.009,.035),col,smoothstep(.004,.004+px*1.35,contour));
    }
    float flare=exp(-sq(uv.x/1.04)-sq((uv.y+.51)/.44));
    col+=power*wave*flare*vec3(.008,.117,.1);
    col+=power*halo*vec3(.006,.045,.078)+glint;
    col=max(col,vec3(.004,.007,.014));
    col=sqrt(clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,.947));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}

void main(){
    vec3 sum=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=mat2(.125,.375,-.375,.125)*dir(float(i)*1.57079633);
        sum+=render(gl_FragCoord.xy+offset);
    }
    fragColor=vec4(.25*sum,1);
}
