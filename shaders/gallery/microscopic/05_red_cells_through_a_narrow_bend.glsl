#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float TAU=6.283185307;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float bell(float x){return exp(-x*x);}
mat2 rot(float a){float s=sin(a),c=cos(a);return mat2(c,s,-s,c);}
float hash(vec2 p){
    uvec2 v=floatBitsToUint(p+137.21);
    uint h=(v.x*1597334677u)^(v.y*3812015801u);
    h=(h^(h>>16))*2246822519u;
    return float(h^(h>>13))*(1./4294967296.);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.61,1.42,-1.42,1.61);
    float a=noise2(p);p=m*p;
    a+=.52*noise2(p);p=m*p;
    return (a+.27*noise2(p))*.559;
}
float bend(float x){return .52*tanh(1.32*x)+.084*x-.052*x*x;}
float widthAt(float x){return 1.53-.85*bell(x*.74)+.067*sin(2.54*x);}
float phase,angle;
vec3 key;
float fold,tilt,yaw,span,squeeze,seed;
mat2 pitch,roll;
float inverseSpan,inverseWidth,thickness;
vec3 material(vec3 p){
    p.x*=inverseSpan;
    p.y-=fold*(.097*p.z+.068*(p.x*p.x-.38));
    p.y*=inverseWidth;
    p.z*=thickness;
    p.z-=fold*(.73*p.y*p.y*(1.-.43*p.x)-.145+.21*p.x+.12*seed*p.y);
    p.yz=pitch*p.yz;
    p.xz=roll*p.xz;
    return p;
}
float disc(vec3 q){
    // Biconcave meridian in units of the outside radius.
    float rr=dot(q.xy,q.xy), v=min(rr,1.);
    float h=.104+v*(.864-.561*v);
    return length(vec2(sqrt(rr)*h,q.z))-h;
}
float field(vec3 p){return disc(material(p));}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.0015;
    return normalize(k.xyy*field(p+k.xyy*e)+k.yyx*field(p+k.yyx*e)
                   + k.yxy*field(p+k.yxy*e)+k.xxx*field(p+k.xxx*e));
}
vec3 wet(vec3 n,float grain){
    vec3 h=normalize(key+vec3(0,0,1));
    float d=sat(dot(n,h));
    float fres=pow(1.-sat(n.z),3.);
    float reflection=pow(d,28.)*.16+pow(d,180.)*.52;
    float strip=bell((dot(n,normalize(vec3(.65,.83,.26)))-.94)*19.);
    return (vec3(.99,.75,.68)*reflection+vec3(.48,.72,.9)*strip*.09)
        *(.48+grain)*(1.+1.5*fres);
}
vec3 cell(vec3 p,float slope,float film){
    vec3 q=material(p);
    vec3 n=normalAt(p);n.x-=slope*n.y;n=normalize(n);
    vec2 uv=q.xy+q.z*vec2(.31,.39)+seed;
    float texture1=fb(uv*15.);
    float grain=fb(uv*126.+texture1);
    float pores=smoothstep(.67,.94,noise2(uv*174.+texture1*2.));
    float tension=noise2(vec2(uv.x*41.,uv.y*172.)+texture1*2.7);
    n=normalize(n+.087*vec3(grain-.5+.53*pores,tension-.5,0.)+.066*vec3(texture1-.5,fb(uv*27.)-.5,0.));
    float r=length(q.xy);
    float cavity=exp(-5.2*r*r);
    float wrap=sat(.43+.61*dot(n,key));
    float rim=pow(1.-sat(n.z),2.);
    float path=0.;
    vec3 through=normalize(vec3(key.xy,-.58));
    through.y-=slope*through.x;
    for(int j=0;j<7;j++)
        path+=.134*(1.-smoothstep(-.054,.054,field(p+through*(.134*float(j)+.064))));
    vec3 trans=exp(-vec3(2.8,9.,16.)*path);
    float light=sat(.48+.36*p.y-.23*p.x);
    vec3 base=vec3(.88,.011,.014)*(.028+.81*wrap*wrap*wrap);
    base+=vec3(1.,.108,.036)*trans*(.025+.59*light*light);
    base*=1.-.76*cavity;
    float shell=exp(-sq((r-.911)*8.));
    vec3 scatter=vec3(1.,.182,.041)*exp(-vec3(2.2,5.7,8.1)*path);
    base+=scatter*(.092+.5*shell)*(.14+.86*light)*(uLightMode==3?2.4:.84);
    base+=vec3(.72,.10,.054)*rim*(.19+light);
    base+=vec3(.082,.002,.011)*sat(-n.y);
    base*=.24+.89*smoothstep(-.9,.77,.24-.6*p.x+.83*p.y+.33*p.z);
    base+=vec3(.068,.002,.009)*(.53+.47*texture1);
    base+=vec3(.66,.39,.28)*pow(sat(dot(n,normalize(vec3(-.67,.65,.35)))),42.)*(.44+.52*grain);
    base+=vec3(.11,.13,.17)*pow(sat(dot(n,normalize(vec3(.44,-.79,.44)))),72.)*(.61+.39*grain);
    base*=.69+.41*texture1+.18*grain+.069*tension-.096*pores;
    base+=vec3(.46,.087,.022)*shell*exp(-film*10.)*(.52+grain);
    base+=wet(n,grain)*(.91-.61*cavity);
    base*=1.-.37*exp(-film*16.);
    if(uLightMode==1)base=vec3((.064+.64*wrap*wrap)*(1.-.58*cavity)+.1*rim)+.48*wet(n,grain);
    return base;
}
// Stretched endothelial mosaic in flow coordinates.
vec2 mosaic(vec2 p){
    vec2 i=floor(p),f=fract(p);float a=8.,b=8.,id=0.;
    for(int j=-1;j<=1;j++)for(int k=-1;k<=1;k++){
        vec2 g=vec2(k,j);
        vec2 v=g+.16+.68*vec2(hash(i+g),hash(i+g+41.))-f;
        float d=dot(v,v);
        if(d<a){b=a;a=d;id=hash(i+g+17.);}
        else b=min(b,d);
    }
    return vec2(sqrt(b)-sqrt(a),id);
}
vec3 wall(vec2 uv,float d,float side,float slope){
    vec2 v=vec2(uv.x+side*8.,d);
    vec2 w=v*vec2(.85,3.25)+.32*vec2(fb(v*3.),fb(v*4.+7.));
    vec2 tile=mosaic(w);
    float seam=exp(-13.*tile.x);
    float fibre=fb(v*vec2(14.,110.)+fb(w*8.)*4.);
    float rough=fb(v*59.);
    float beading=noise2(v*vec2(49.,93.)+w*6.);
    float ridge=bell((d-.035-.032*fibre)*28.);
    float height=.045*fb(v*6.)+.009*fibre+.005*rough-.014*seam+.006*beading+.016*ridge;
    float sideLight=sat(.55-.44*side+.23*sin(3.1*uv.x));
    vec3 n=normalize(vec3(slope*side,-side,sqrt(max(.0,d)*5.))+
        vec3(dFdx(height),dFdy(height),0.)*uResolution.y*.105);
    float lam=sat(.46+.51*dot(n,key));
    vec3 tint=mix(vec3(.066,.021,.05),vec3(.55,.122,.103),sideLight*.69+.28*tile.y);
    vec3 c=tint*(.32+lam*lam)*(.44+.75*fibre+.38*rough)*(1.-.57*seam);
    c+=vec3(.76,.212,.113)*exp(-max(d,0.)*7.)*(.4+.66*sideLight)*(.44+fibre);
    c+=wet(n,rough)*.37;
    c+=vec3(.69,.31,.17)*ridge*(.15+smoothstep(.37,.96,beading))*(.22+.66*sideLight);
    c*=.91+.17*beading;
    return c*exp(-.92*max(d,0.));
}
vec3 aces(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
    phase=fract(uTime/3.);
    angle=phase*TAU;
    vec2 screen=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 uv=rot(-.14)*screen*(uCamMode==1?2.06:4.92);
    key=normalize(uLightMode==2?vec3(.97,.24,.07):uLightMode==3?vec3(-.39,.57,-.84):vec3(-.55,.81,.57));
    float x=uv.x,y=uv.y-bend(x);
    float slope=(bend(x+.005)-bend(x-.005))*100.;
    float side=y>0.?1.:-1.;
    float width=widthAt(x)+.20*uOpen+.09*(fb(vec2(x*4.,side*19.))-.5)+.022*(noise2(vec2(x*38.,side))-.5);
    float d=abs(y)-width;
    vec3 tissue=wall(uv,d,side,slope);
    float flow=2.*(phase-.4)-.022*sin(2.*angle-1.6*TAU);
    float index=floor(x/2.65-flow+.5);
    float center=(index+flow)*2.65;
    seed=mod(index,2.)*2.-1.;
    fold=bell((center-.16)*.79)*(1.-.26*uOpen);
    span=1.+.119*fold;
    // Constrain both ends of a disc independently as they cross the throat.
    float gap=widthAt(x)+.20*uOpen;
    float rest=1.-.24*fold, limit=gap*.805;
    float blend=sat(.5+.5*(rest-limit)/.28);
    squeeze=mix(rest,limit,blend)-.28*blend*(1.-blend);
    float ds=blend*.805*(widthAt(x+.002)-widthAt(x-.002))*250.;
    slope+=ds*y/squeeze;
    inverseSpan=1./span;
    inverseWidth=1./squeeze;
    thickness=span*squeeze;
    tilt=(1.-fold)*(.42*seed+.33*sin(center*1.7+seed))+.105;
    yaw=(1.-fold)*(.39*sin(center*1.83)-.18*seed);
    pitch=rot(tilt);roll=rot(yaw);
    vec2 xy=vec2(x-center,y-smoothstep(.72,1.39,gap)*.13*sin(center*1.72+seed));
    float cloud=fb(vec2(x,y)*2.);
    vec3 bg=mix(vec3(.021,.005,.022),vec3(.014,.078,.105),sat(.39+.27*x+.41*y+.47*(cloud-.5)));
    bg+=vec3(.213,.036,.038)*exp(2.8*min(0.,d))*(.38+cloud);
    bg*=1.-.82*exp(-.86*dot(xy,xy));
    float shadow=exp(-1.9*sq((xy.x-.14)/span)-1.07*sq((xy.y+.16)/squeeze));
    float occlude=exp(-2.6*sq(xy.x/span)-4.*max(0.,width-squeeze));
    tissue*=1.-.51*occlude;
    bg*=1.-.45*occlude*exp(-abs(d)*3.);
    tissue*=1.-.88*shadow;
    vec3 col=vec3(0.);
    float blur=.001+.023*smoothstep(1.35,3.42,abs(x));
    float spin=.52*noise2(gl_FragCoord.xy*.17);
    int samples=abs(x)<1.32?1:4;
    for(int sampleID=0;sampleID<samples;sampleID++){
        float theta=spin+float(sampleID)*1.570796;
        vec2 offset=(samples==1?0.:blur)*.61*vec2(cos(theta),sin(theta));
        vec3 layer=bg;
        if(abs(xy.x)<span*1.07&&abs(xy.y)<squeeze*1.16+.27&&d<.02){
            vec3 p=vec3(xy+offset,1.48);
            float nearest=1.,bestZ=p.z;
            float previous=p.z;
            for(int i=0;i<80;i++){
                float dist=field(p);
                if(dist<nearest){nearest=dist;bestZ=p.z;}
                if(dist<.0007){
                    // Estimate signed interior coverage from the next small depth interval.
                    nearest=min(nearest,field(p-vec3(0.,0.,.033)));
                    if(dist<0.){
                        float end=p.z;
                        for(int b=0;b<5;b++){
                            p.z=.5*(previous+end);
                            if(field(p)>0.) previous=p.z; else end=p.z;
                        }
                    }
                    bestZ=p.z;
                    break;
                }
                previous=p.z;
                p.z-=min(.41,max(.00024,dist*.75));
                if(p.z< -1.24)break;
            }
            float aa=(uCamMode==1?.52:1.42)/uResolution.y+.17*blur;
            if(nearest<.0007+aa){
                p.z=bestZ;
                layer=mix(bg,cell(p,slope,max(0.,-d)),1.-smoothstep(.0007-aa,.0007+aa,nearest));
            }
        }
        col+=layer/float(samples);
    }
    col=mix(col,bg,.28*smoothstep(1.45,3.6,abs(x)));
    col=mix(col,tissue,smoothstep(-.006,.006,d));
    for(int j=0;j<4;j++){
        float l=float(j);
        vec2 st=vec2(x,y)*vec2(2.7,3.7)-vec2((9.+l)*phase,0.)+l*18.;
        vec2 id=floor(st);
        id.x=mod(id.x,9.+l);
        vec2 delta=fract(st)-.25-.5*vec2(hash(id),hash(id+57.));
        float mote=exp(-dot(delta,delta)*(700./(1.+l*l*2.)));
        col+=vec3(.87,.52,.38)*mote*sq(hash(id+7.))*.16/(1.+l)*smoothstep(.01,.19,-d);
    }
    col*=1.-.79*dot(screen,screen);
    col=pow(aces(col+.0019),vec3(.45455));
    col+=.012*(hash(gl_FragCoord.xy)-.5);
    if(uLightMode==1)col=vec3(dot(col,vec3(.299,.587,.114)));
    fragColor=vec4(col,1.);
}
