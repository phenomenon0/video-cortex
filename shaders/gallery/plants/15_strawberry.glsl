#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-15-strawberry
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Strawberry on the vine. Orthographic three-second inspection.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.2831853;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    return .56*noise2(p)+.28*noise2(p*2.07+11.)+.16*noise2(p*4.13-5.);
}
mat2 turn(float a){ float c=cos(a),s=sin(a); return mat2(c,s,-s,c); }
vec3 globe(vec3 p){
    float y=p.y/.77;
    p.x-=.055*y*y-.018*y;
    p.z+=.03*y;
    float r=.612+.197*y-.039*y*y+.018*sin(8.*p.x+3.*y)*sin(6.*p.z-2.*y);
    p.xz/=vec2(r,.94*r);
    return vec3(p.x,y+.065*exp(-7.*dot(p.xz,p.xz))*smoothstep(.4,.9,y),p.z);
}
float berry(vec3 p){return (length(globe(p))-1.)*.52;}
vec2 stalk(float y){
    float h=y-.71;
    return vec2(.034+.29*h+.68*h*h,-.03-.24*h);
}
// Two alternating whorls. Each blade curls along its midrib and folds across it.
vec3 blade(vec3 p,float i){
    vec2 q=turn(i*.628319+.23+.13*sin(i*73.))*(p.xz-vec2(.034,-.03));
    float k=mod(i,2.),l=.48+.07*sin(i*2.7)-.084*k;
    float t=q.x/l;
    float side=q.y-.044*sin(4.*t)*sin(i*5.);
    float lift=i==4.?.074:i==5.?.041:0.;
    float h=lift*t*t+.724+.055*k+.065*sin(3.14*t)-(.124+.043*sin(i*4.))*t*t
        +(.08+.102*cos(i*7.))*t*t*t*t+.3*abs(side)+side*.42*sin(i+3.*t);
    return vec3(t,side,p.y-h);
}
float widthAt(float t,float i){
    return (1.+.037*sin(t*53.+4.*i)+.019*sin(91.*t))*(.11+.02*cos(i)-.034*mod(i,2.))*pow(max(0.,sin(3.14159*sat(t))),.82)*(1.19-.56*t);
}
vec2 foliage(vec3 p,bool skip){
    vec2 d=vec2(length(p.xz-stalk(p.y))-.024-.038*exp(-14.*max(0.,p.y-.71)),1.);
    d.x=max(d.x,.68-p.y);
    if(skip && (p.y<.48||p.y>.99||length(p.xz)>.65))return vec2(min(d.x,.054+max(max(.48-p.y,p.y-.99),length(p.xz)-.65)),1.);
    for(int j=0;j<10;j++){
        float i=float(j);
        vec3 b=blade(p,i);
        float e=max(.37*max(-b.x,b.x-1.),max(abs(b.y)-widthAt(b.x,i),.69*abs(b.z)-.006));
        if(e<d.x)d=vec2(e,2.+i);
    }
    return d;
}
vec2 crown(vec3 p){return foliage(p,true);}
vec2 scene(vec3 p){
    float f=berry(p);
    vec2 c=crown(p);
    return f<c.x?vec2(f,0.):c;
}
vec3 normalAt(vec3 p,float m){
    vec2 k=vec2(1,-1);
    vec3 n=vec3(0);
    for(int j=0;j<4;j++){
        vec3 a=j==0?k.xyy:j==1?k.yyx:j==2?k.yxy:k.xxx;
        vec3 q=p+a*.0006;
        n+=a*(m==0.?berry(q):crown(q).x);
    }
    return normalize(n+vec3(0,1e-9,0));
}
float shade(vec3 p,vec3 n,vec3 l){
    float v=1.;
    if(p.y<.04)return 1.;
    for(int i=0;i<60;i++){
        float s=.012*exp(.071*float(i));
        vec3 q=p+n*.007+l*s;
        if(q.y<.36)continue;
        float d=foliage(q,false).x;
        d=min(d,berry(q)+max(0.,.60-p.y));
        v=min(v,4.4*d/s);
        if(v<.001)break;
    }
    return mix(1.,smoothstep(0.,1.,v),smoothstep(.04,.28,p.y));
}
// Equal area spiral in growth coordinates. Retain the local displacement
// in a tangent basis so the achene can have its own orientation and normal.
vec3 socket(vec3 g,out vec2 slope){
    slope=vec2(0);
    float start=max(0.,floor(111.*(g.y+1.))-26.);
    vec2 a=turn(2.3999632*start)[0];
    vec3 win=vec3(5.,5.,0.); float best=10.;
    for(int j=0;j<54;j++){
        float i=start+float(j);
        if(i>=217.)break;
        float z=(i+.5)/111.-1.;
        vec2 x=a*sqrt(1.-z*z);
        vec3 d=g-vec3(x.x,z,x.y);
        if(dot(d,d)<.04){
            float h=hash(vec2(17.3*i+1.,12.+.49*i));
            vec3 east=normalize(vec3(g.z,0.,-g.x)+vec3(.00001,0,0));
            vec2 v=vec2(dot(d,east),dot(d,cross(g,east)))+.055*(vec2(h,hash(vec2(7.,i)))-.5);
            v=turn(.62*(h-.5))*v*vec2(10.6,8.4);
            v*=vec2(.91+.21*h,1.04-.13*h);
            float r=dot(v,v);
            float lip=sqrt(r)-.77;
            slope+=turn(-.62*(h-.5))*v*(2.22*exp(-2.71*r)-.66*lip*exp(-17.*lip*lip)/max(.1,sqrt(r)));
            if(r<best){best=r;win=vec3(v,h);}
        }
        a=turn(2.3999632)*a;
    }
    return win;
}
vec3 garden(vec2 uv){
    float f=fbm(uv*2.+7.);
    vec3 c=mix(vec3(.004,.01,.008),vec3(.069,.108,.051),smoothstep(.26,.89,f+.1*uv.y));
    for(int j=0;j<22;j++){
        float i=float(j);
        vec2 q=vec2(hash(vec2(i,3.)),hash(vec2(i,6.)))*vec2(3.4,2.6)-vec2(1.7,1.25);
        c+=vec3(.38,.41,.23)*(1.-smoothstep(.065,.18,length(uv-q)))*sq(sat(q.y+.38))*.14;
    }
    return c;
}
vec3 render(vec2 uv){
    float phase=TAU*fract(uTime/3.);
    float a=.56*sin(phase),b=.31+.11*cos(phase);
    vec3 V=vec3(sin(a)*cos(b),sin(b),cos(a)*cos(b));
    vec3 X=vec3(cos(a),0,-sin(a)),Y=cross(V,X);
    vec2 xy=turn(-.27)*(uv+vec2(.025,.064));
    if(uCamMode==1)xy=xy*.41+vec2(-.105,.22);
    vec3 o=X*xy.x+Y*xy.y+V*1.45;
    float t=.27;vec2 h;
    for(int j=0;j<110;j++){
        h=scene(o-V*t);
        if(h.x<.00045||t>2.6)break;
        t+=h.x*.67;
    }
    if(t>2.6||h.x>.0005)return garden(xy+vec2(.4*a,.2*b));
    vec3 p=o-t*V,N=normalAt(p,h.y),n=N;
    vec3 L=normalize(-.73*X+.82*Y+.59*V);
    if(uLightMode==2)L=normalize(.98*X+.22*Y+.03*V);
    if(uLightMode==3)L=normalize(-.32*X+.43*Y-.82*V);
    vec3 H=normalize(V+L);
    float sh=shade(p,N,L);
    vec2 uvp=vec2(.65*atan(p.x,p.z+.00001),p.y);
    if(h.y>.5)uvp=p.xz+p.y*vec2(.61,-.7);
    float grain=fbm(uvp*160.)-.5;
    if(h.y>.5){
        float vein=0.,s=.5;
        if(h.y>1.5){
            vec3 q=blade(p,h.y-2.);
            s=q.x;
            vein=exp(-340.*abs(q.y))+.32*exp(-22.*abs(fract(6.*s-12.*abs(q.y)+.15*sin(12.*s+h.y)+.5)-.5));
        }else vein=.4+.36*sin(330.*(p.x-stalk(p.y).x));
        vec3 leaf=mix(vec3(.012,.066,.006),vec3(.19,.353,.028),sat(.5*s+vein+.35*grain));
        return leaf*(.31+sh*(max(dot(n,L),0.)+.46*abs(dot(n,L))))*(.57+.55*s)+.034*sh*pow(sat(dot(n,H)),21.);
    }
    vec2 slope;
    vec3 g=normalize(globe(p)),c=socket(g,slope);
    vec3 U=normalize(vec3(g.z,0,-g.x)+vec3(.00001,0,0)),W=cross(N,U);
    float r=length(c.xy),pit=exp(-2.45*r*r);
    vec2 k=c.xy/vec2(.265,.355)*(1.+.33*c.y)/(.86+.23*c.z);
    k.x+=.12*k.y*k.y*(c.z-.5);
    float d=length(k);
    vec2 axy=turn(-.62*(c.z-.5))*k;
    float rind=fbm(uvp*41.)-.5;
    float crease=sin(21.*c.x+4.*rind+sin(c.y*8.))*exp(-3.*r*r);
    slope.x+=.065*crease;
    vec3 tangent=U*slope.x+W*slope.y;
    n=normalize(N-tangent+(.38*grain+.34*rind)*U+.22*(noise2(uvp*91.)-.5)*W);
    float cloud=fbm(uvp*8.);
    vec3 pigment=mix(vec3(.35,.002,.005),vec3(1.19,.031,.009),sat(.16+.61*cloud+.19*g.y+.38*grain+.41*rind));
    pigment+=vec3(.12,.125,.018)*smoothstep(.66,1.,g.y);
    float light=sat(dot(n,L)),wrap=sat(.55+.45*dot(N,L));
    vec3 skin=pigment*(vec3(.089,.055,.062)+.38*wrap*wrap*(.54+.46*sh)+light*.72*sh)*(1.-.84*pit+.05*crease);
    skin+=sh*(.027*pow(sat(dot(n,H)),14.)+.22*pow(sat(dot(n,H)),67.)+.78*pow(sat(dot(n,H)),238.))*(1.-pit);
    skin+=vec3(.46,.031,.01)*sq(1.-sat(dot(N,V)))*wrap;
    vec3 kn=normalize(N*sqrt(max(.04,1.-d*d))+.76*(U*axy.x+W*axy.y));
    vec3 seed=mix(vec3(.36,.079,.008),vec3(.93,.52,.11),c.z)*(.17+.85*sh*sat(dot(kn,L)));
    float groove=exp(-43.*sq(k.x+.12*sin(2.8*k.y)))*sat(1.-k.y*k.y);
    seed*=.72+.49*rind+.39*grain+.13*abs(k.x)-.19*groove;
    seed*=.68+.32*smoothstep(-.8,.36,k.y);
    seed+=.23*pow(sat(dot(kn,H)),32.)*sh;
    return mix(skin,seed,1.-smoothstep(.89,1.08,d));
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec2 offset=vec2(.49,.42)/uResolution.y;
    vec3 c=.5*(render(uv-offset)+render(uv+offset));
    c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),.0006,1.));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
