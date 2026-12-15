#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-12-quartz-cluster
// Quartz cluster
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

float hash2(vec2 cell) {
    uvec2 v = uvec2(ivec2(floor(cell)));
    uint n = (v.x * 1597334677u) ^ (v.y * 3812015801u);
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n ^ (n >> 13u)) / 4294967296.;
}

float noise2(vec2 p) {
    vec2 cell = floor(p), f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1,0)),f.x),
               mix(hash2(cell+vec2(0,1)),hash2(cell+1.),f.x), f.y);
}

float cloud(vec2 p) {
    return .52*noise2(p)+.27*noise2(p*2.13+5.)+.14*noise2(p*4.37-9.)+.07*noise2(p*9.17);
}

vec2 frame() {
    return (2.*gl_FragCoord.xy-uResolution.xy)/min(uResolution.y,uResolution.x*.9);
}

// Intersections of prismatic and rhombohedral half-spaces track both surfaces.
// Bend the view ray on entry, trace internal reflections and look through neighboring prisms.
struct Crystal{mat3 axes;vec3 base;float width;float height;float twist;};
struct Span{float enter;float leave;vec3 front;vec3 back;};

const int N=86;
Crystal shape(int index){
    float i=float(index),r=hash2(vec2(i,71)),b=hash2(vec2(i,17)),a=2.39996*i+.37*b;
    float ring=sqrt(max(0.,(i-8.5)/77.));
    vec2 root=vec2(.842*cos(a),.435*sin(a))*ring;
    float w=.028+.073*r,h=.164+.28*b+.092*r;
    vec2 tilt=root*.83+.46*vec2(r-.5,b-.5);
    float y=-.488-.111*ring*ring;
    if(index==0){root=vec2(-.16,-.07);tilt=vec2(.18,-.07);h=1.61;w=.213;a=.71;}
    if(index==1){root=vec2(.26,-.19);tilt=vec2(.50,-.18);h=1.30;w=.161;a=.73;}
    if(index==2){root=vec2(-.41,.03);tilt=vec2(-.50,.19);h=1.03;w=.147;a=.84;}
    if(index==3){root=vec2(-.43,-.19);tilt=vec2(-.22,-.24);h=1.16;w=.123;a=.24;}
    if(index==4){root=vec2(-.11,.23);tilt=vec2(-.27,.47);h=.83;w=.139;a=.07;}
    if(index==5){root=vec2(.26,.16);tilt=vec2(.46,.34);h=.82;w=.131;a=.38;}
    if(index==6){root=vec2(.60,.012);tilt=vec2(.96,.18);h=.64;w=.114;a=.95;}
    if(index==7){root=vec2(.085,.23);tilt=vec2(.14,.46);h=.57;w=.099;a=.82;}
    if(index==8){root=vec2(-.59,.09);tilt=vec2(-1.09,.53);h=.57;w=.093;a=.42;}
    if(index==9){root=vec2(.154,-.18);tilt=vec2(.15,-.32);h=1.21;w=.131;a=.60;}
    if(index==10){root=vec2(-.30,.15);tilt=vec2(-.19,.23);h=1.03;w=.116;a=.59;}
    if(index==11){root=vec2(.41,-.02);tilt=vec2(.89,.01);h=.89;w=.126;a=.22;}
    if(index==12){root=vec2(-.55,.03);tilt=vec2(-.88,-.16);h=.87;w=.098;a=.28;}
    if(index<13)y=-.55;
    vec3 Y=normalize(vec3(tilt.x,1.,tilt.y)),X=normalize(cross(Y,vec3(0,0,1)));
    return Crystal(mat3(X,Y,cross(X,Y)),vec3(root.x,y,root.y),w,h,a);
}
void plane(vec3 o,vec3 d,vec3 n,float c,inout Span s){
    float den=dot(n,d),rem=c-dot(n,o);
    if(abs(den)<.00001){if(rem<0.)s.leave=-99.;return;}
    float t=rem/den;
    if(den<0. && t>s.enter){s.enter=t;s.front=normalize(n);}
    if(den>0. && t<s.leave){s.leave=t;s.back=normalize(n);}
}
Span clipPrism(Crystal c,vec3 o,vec3 d){
    mat3 basis=transpose(c.axes);vec3 p=basis*(o-c.base),v=basis*d;
    Span s=Span(-99.,99.,vec3(0),vec3(0));
    plane(p,v,vec3(0,-1,0),.08,s);
    for(int i=0;i<6;i++){
        float a=c.twist+float(i)*1.04719755;
        vec3 n=vec3(cos(a),0,sin(a));plane(p,v,n,c.width,s);
        n.y=.91;
        plane(p,v,n,c.height*n.y+c.width*.19*mod(float(i),2.),s);
    }
    s.front=c.axes*s.front;s.back=c.axes*s.back;return s;
}

float sq(float x){return x*x;}
vec3 studio(vec3 d){
    if(uLightMode==2)d.xz=mat2(.6,.8,-.8,.6)*d.xz;
    if(uLightMode==3){d.z=-d.z;d.y+=.28;}
    vec3 sky=mix(vec3(.006,.011,.019),vec3(.20,.36,.55),smoothstep(-.16,.95,d.y));
    float strip=exp(-sq((d.x+.63)/.125))*smoothstep(-.13,.25,d.y);
    float silk=smoothstep(.23,.40,d.y)*smoothstep(.12,.3,d.z)*smoothstep(-.5,-.26,d.x);
    float rim=exp(-sq((d.z+.35)/.105))*smoothstep(-.4,.15,d.y);
    return sky+strip*vec3(3.,4.,5.)+silk*vec3(1.5,1.46,1.33)+rim*vec3(2.8,1.94,1.18);
}
float bed(vec3 ro,vec3 rd,out vec3 n){
    vec3 scale=vec3(1.065,.254,.636),o=(ro-vec3(-.035,-.626,0.))/scale,d=rd/scale;
    float nearT=-40.,farT=40.;
    for(int i=0;i<26;i++){
        float k=float(i),y=1.-2.*(k+.5)/26.,a=2.39996*k;
        vec3 face=vec3(cos(a)*sqrt(1.-y*y),y,sin(a)*sqrt(1.-y*y));
        float den=dot(face,d);if(abs(den)<.000001)continue;float t=(.93+.09*hash2(vec2(k,31.))-dot(face,o))/(sign(den)*max(.000001,abs(den)));
        if(den<0. && t>nearT){nearT=t;n=normalize(face/scale);}
        if(den>0.)farT=min(t,farT);
    }
    return nearT>0. && farT>=nearT?nearT:80.;
}

float stone(vec3 p){
    vec2 xy=p.xy+floor(p.z)*vec2(31.,71.);
    float z=fract(p.z);
    return mix(noise2(xy),noise2(xy+vec2(31.,71.)),z*z*(3.-2.*z));
}
float rock(vec3 p){
    return .51*stone(p)+.27*stone(p*2.12)+.15*stone(p*4.41)+.07*stone(p*9.14);
}
float ridge(vec3 p){
    vec3 q=(p+vec3(.038,.612,0))/vec3(1.04,.249,.607);
    return max((length(q)-.975)*.34+.104*(rock(p*7.)-.48)+.021*(rock(34.*p)-.5),-.818-p.y);
}
float host(vec3 o,vec3 d,out vec3 n){
    vec3 q=o+vec3(.038,.612,0);
    vec3 sc=vec3(1.26,.36,.76),v=d/sc;
    q/=sc;
    float a=dot(v,v),b=dot(v,q),disc=b*b-a*(dot(q,q)-1.);
    n=vec3(0,1,0);
    if(disc<0.)return 80.;
    float t=(-b-sqrt(disc))/a,end=(-b+sqrt(disc))/a;
    for(int i=0;i<95;i++){
        vec3 p=o+t*d;
        float h=ridge(p);
        if(h<.001){
            vec2 e=vec2(.002,0);
            n=normalize(vec3(ridge(p+e.xyy)-ridge(p-e.xyy),ridge(p+e.yxy)-ridge(p-e.yxy),ridge(p+e.yyx)-ridge(p-e.yyx)));
            return t;
        }
        t+=.36*h;
        if(t>end)break;
    }
    return 80.;
}
vec3 matrixColor(vec3 p,vec3 n){

    float f=rock(p*14.+stone(p*8.)),g=rock(p*91.);
    vec3 mineral=mix(vec3(.025,.015,.011),vec3(.22,.106,.049),smoothstep(.36,.71,f+.37*(g-.5)));
    mineral=mix(mineral,vec3(.65,.57,.48),smoothstep(.621,.84,g+.38*(f-.5)));
    return mineral*(.122+.76*max(0.,dot(n,normalize((uLightMode==3?vec3(.31,.58,-1.):uLightMode==2?vec3(1.,.24,.12):vec3(-.57,.83,.40))))))*(.26+1.5*g)*(.24+.76*smoothstep(-.82,-.64,p.y));
}
vec3 scene(vec3 o,vec3 d){
    vec3 n=vec3(0,1,0);float mt=host(o,d,n);
    float floorT=(-.818-o.y)/min(-.0001,d.y);
    vec3 gp=o+floorT*d;float contact=exp(-dot(gp.xz/vec2(.95,.46),gp.xz/vec2(.95,.46)));
    vec3 result=vec3(.026,.038,.046)*(.45+1.26*smoothstep(-1.,3.,-gp.z))*(.92+.15*cloud(clamp(gp.xz,-15.,15.)*6.)*(1.-smoothstep(1.,4.,length(gp.xz))))*(1.-.90*contact);
    // Refracted silhouettes land in a denser shadow directly beneath the bed.
    float softShade=exp(-pow(abs((gp.x-.18)/.98),2.)-pow(abs((gp.z+.19)/.59),2.));
    result*=1.-.49*softShade;
    float nearest=min(floorT,mt);
    if(mt<min(79.,floorT)){
        vec3 point=o+d*mt;
        float cover=1.;
        // Short-range relief occlusion on the iron-rich matrix.
        for(int k=1;k<=4;k++){
            float r=.013*float(k*k);
            cover=min(cover,smoothstep(-.21,.82,ridge(point+n*r)/r));
        }
        result=matrixColor(point,n)*(.38+.62*cover);
    }
    int which=-1;Span first=Span(0.,0.,vec3(0),vec3(0));
    for(int i=0;i<N;i++){
        Span s=clipPrism(shape(i),o,d);
        if(s.enter<nearest && s.enter<s.leave && s.enter>0.){nearest=s.enter;which=i;first=s;}
    }
    if(which<0)return result;
    Crystal c=shape(which);vec3 entry=o+first.enter*d;
    vec3 surf=transpose(c.axes)*(entry-c.base);
    float roughness=.008+.015*cloud(surf.xy*16.+surf.z*27.);
    vec3 bump=vec3(noise2(surf.xy*24.)-.5,noise2(surf.zy*38.)-.5,noise2(surf.xz*29.)-.5);
    first.front=normalize(first.front+roughness*bump);
    vec3 travel=refract(d,first.front,1./1.544),p=entry+.00025*travel;
    vec3 lightPath=vec3(1.),internal=vec3(0.);float lengthInside=0.;
    for(int bounce=0;bounce<3;bounce++){
        Span inner=clipPrism(c,p,travel);float path=max(.0001,inner.leave);
        vec3 opaqueN=vec3(0,1,0);
        float bedT=bed(p,travel,opaqueN);
        bool blocked=bedT<path;
        path=min(path,bedT);
        vec3 local=transpose(c.axes)*(p+.50*path*travel-c.base);
        float mist=0.;
        for(int m=0;m<7;m++){
            vec3 q=local+transpose(c.axes)*travel*path*((float(m)-3.)/7.);
            q.y+=.48*q.x+.26*q.z;
            float w=rock(q*vec3(13,18,11)+float(which));
            mist+=smoothstep(.48,.73,w)*(.32+smoothstep(.47,.63,stone(q*69.)));
        }
        mist*=.24+.86*(1.-smoothstep(.35,.92,local.y/c.height))+.22*hash2(vec2(which,63));
        float cloudy=.047+.19*hash2(vec2(float(which),9.))+2.1*exp(-3.9*max(0.,local.y)/c.height);
        float veil=abs(local.y-.43*c.height-.51*local.x+.11*(cloud(local.xz*9.+float(which))-.5));
        float fracture=exp(-veil*75.)*smoothstep(.29,.72,cloud(local.xz*22.));
        float extinction=path*(.135+cloudy*1.24+mist*.31)+.40*fracture;
        vec3 atten=exp(-extinction*vec3(1.54,1.20,1.02));
        internal+=lightPath*(1.-atten)*vec3(.32,.435,.53)*(.21+.86*smoothstep(-.57,.15,p.y))*(.76+.145*mist);lightPath*=atten;lengthInside+=path;
        // Sparse healed fissures terminate within the crystal. Intersect the ray
        // with each plane so the feathering stays behind the exterior facets.
        vec3 start=transpose(c.axes)*(p-c.base),dir=transpose(c.axes)*travel;
        for(int k=0;k<6;k++){
            float j=float(k),sgn=mod(j,2.)*2.-1.;
            vec2 rand=vec2(hash2(vec2(j,which)),hash2(vec2(j,which+99)));
            vec3 planeN=normalize(vec3(2.6*(rand.x-.5),.64,2.*(rand.y-.5)));
            float den=dot(dir,planeN);
            float ft=(c.height*(.08+.14*j+.10*rand.x)-dot(start,planeN))/(abs(den)<.0001?.0001:den);
            if(ft>0. && ft<path){
                vec3 at=start+dir*ft;vec2 st=at.xz/c.width;
                float spread=1.-smoothstep(.20,1.06,length(st-vec2(.40*sgn,-.15)));
                float feather=rock(at*vec3(74.,91.,148.)+j*8.);
                float trace=exp(-abs(.58-length(st+.10*feather))*17.);
                float film=spread*(.016+.71*trace*feather+.69*smoothstep(.54,.74,feather));
                internal+=lightPath*film*vec3(.85,.88,.86);
                lightPath*=1.-film*.82;
            }
        }
        if(blocked){
            internal+=lightPath*matrixColor(p+bedT*travel,opaqueN);
            lightPath=vec3(0.);break;
        }
        p+=path*travel;
        vec3 escaped=refract(travel,-inner.back,1.544);
        if(dot(escaped,escaped)>.1){travel=escaped;p+=.001*travel;break;}
        travel=reflect(travel,inner.back);p+=.0005*travel;
    }
    vec3 beyond=studio(travel)*.72,bn=vec3(0,1,0);
    float best=bed(p,travel,bn);if(best<60.)beyond=matrixColor(p+best*travel,bn);
    for(int j=0;j<N;j++){
        if(j==which)continue;
        Span next=clipPrism(shape(j),p,travel);
        // Intergrowth can place the exit point already inside a neighbor.
        bool inside=next.enter<0. && next.leave>.002;
        float distance=inside?next.leave:next.enter;
        if(next.enter<next.leave && distance>.002 && distance<best){
            best=distance;vec3 normal=inside?-next.back:next.front;
            vec3 hitOther=p+distance*travel;
            float clouding=cloud(hitOther.xy*7.+hitOther.z*12.);
            beyond=.012+studio(reflect(travel,normal))*(.28+.33*clouding);
        }
    }
    float grazing=1.-abs(dot(d,first.front)),f=.046+.954*pow(max(0.,grazing),5.);
    vec3 reflected=studio(reflect(d,first.front));
    vec3 local=transpose(c.axes)*(entry-c.base);
    float face=abs(dot(first.front,c.axes[1]));

    float embed=smoothstep(-.04,.165,ridge(entry));
    float growth=cloud(vec2(local.y*176.,dot(local.xz,vec2(3.5,6.))));
    // Distance to the nearest adjacent facet, excluding the hit plane.
    float edge=5.;
    for(int i=0;i<6;i++){
        float a=c.twist+float(i)*1.04719755;
        vec2 m=vec2(cos(a),sin(a));
        float d1=c.width-dot(m,local.xz);
        float d2=.91*(c.height-local.y)+c.width*.19*mod(float(i),2.)-dot(m,local.xz);
        if(d1>.00001)edge=min(edge,d1);
        if(d2>.00001)edge=min(edge,d2);
    }
    float bevel=exp(-edge*580.);
    float weight=(1.-smoothstep(.05,.4,face))*.075*smoothstep(.53,.77,growth);
    reflected+=vec3(1.62,2.13,2.6)*exp(-sq((reflect(d,first.front).x+.47+.14*entry.y)/.15));
    return (.29+.71*embed)*(bevel*vec3(.29,.38,.42)*(.24+growth)+mix(internal+lightPath*beyond,reflected,min(.98,f+weight))+.007*min(2.,lengthInside));
}
// Filmic fit by Krzysztof Narkowicz.
void main(){
    float phase=6.2831853*fract(uTime/3.);
    float az=.11+.32*sin(phase-2.51);
    float el=.265+.087*cos(phase-2.51);
    vec3 v=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 rt=normalize(cross(vec3(0,1,0),v)),up=cross(v,rt);
    float scale=uCamMode==1?.48:1.215;
    vec3 focus=uCamMode==1?vec3(.016,.665,0.):vec3(0,.052,0);
    vec3 c=vec3(0);
    const vec2 offsets[4]=vec2[4](vec2(-.375,-.125),vec2(.125,-.375),vec2(.375,.125),vec2(-.125,.375));
    for(int j=0;j<4;j++){
        vec2 uv=(frame()+offsets[j]*2./uResolution.y)*scale;
        c+=.25*scene(focus+v*5.4,normalize(-5.4*v+rt*uv.x+up*uv.y));
    }
    c*=.85*exp(-.19*dot(frame(),frame()));
    c=max(c,vec3(.002));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
