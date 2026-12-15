#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-01-impact-splash-crown
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Impact splash crown | high speed macro study, three seconds per impact.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
const float TAU=6.283185307;
float t,lift,base,phase;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float join(float a,float b,float k){
    float h=max(k-abs(a-b),0.);
    return min(a,b)-.25*h*h/k;
}
float hash(float v){
    vec3 p=fract(vec3(v,23.,v)*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
float rise(float age){
    float u=clamp(age/1.62,0.,1.);
    return 4.*u*(1.-u);
}
float foot(float age){return .095+.64*(sqrt(max(age,.0)+.035)-.187);}
float sector(float a){return (15.*a+.87*sin(3.*a+.4)+.54*sin(5.*a)+.55)/TAU;}
float height(float a,float id,float l,float age,float finger){
    float h=.332+.053*sin(3.*a+.7)+.032*cos(7.*a+age)+.023*sin(5.*a);
    float recoil=smoothstep(.0,.24,age-(.47+.235*hash(id+7.)));
    return l*(h+(.98-.35*recoil)*(.128+.246*hash(id))*finger*smoothstep(.04,.57,age));
}
float radius(float a,float y,float b,float l,float age){
    float dr=.014*sin(5.*a+age)+.009*sin(9.*a-3.*y)+.006*sin(17.*a+5.*y);
    dr+=.0065*sin(26.*a+sin(9.*a)+y*7.-age*3.)+.0035*cos(42.*a+sin(14.*a)-y*12.+age*4.);
    return b+y*(.15+.42*y+.11*sin(3.*a+1.)+.052*cos(8.*a))+l*dr;
}
float pool(vec2 q,float r){
    float d=r-base;
    float wave=r-.1-1.16*max(t,0.)+.011*sin(q.x*8.+q.y*4.);
    float packet=.022*bell(wave/.28)*cos(22.*wave+13.*wave*wave)
        +.008*bell((wave+.29)/.23)*cos(34.*wave+sin(q.x*5.+q.y*2.));
    float cavity=-.15*bell(r/(.77*base))*lift;
    float wake=r-.12-1.19*(t-1.5);
    packet+=.018*bell(wake/.31)*cos(21.*wake)*smoothstep(1.51,1.78,t);
    float jet=.344*bell((t-1.69)/.29)*exp(-sq(r/.122)-.27*sq(sq(r/.122)));
    float collapse=r-.87-1.04*(t-1.6);
    packet+=.022*bell(collapse/.172)*cos(24.*collapse)*smoothstep(1.39,1.63,t);
    return (packet+.043*bell(d/.12)*lift+cavity+jet)*smoothstep(0.,.15,t)*(1.-smoothstep(1.85,2.46,t));
}
float surface(vec3 p){
    float r=length(p.xz);
    float water=p.y-pool(p.xz,r);
    if(lift<=.0)return water;
    float a=atan(p.z,p.x+1.e-8),s=sector(a),i=floor(s+.5),id=mod(i,15.);
    float width=.102+.065*hash(id+32.);
    float f=bell((s-i)/width);
    float lip=height(a,id,lift,t,0.);
    float peak=height(a,id,lift,t,1.)-lip;
    float h=lip+peak*f;
    float submerge=.094*(1.-smoothstep(0.,.29,lift));
    lip-=submerge;
    h-=submerge;
    float x=r-radius(a,max(p.y,0.),base,lift,t);
    // Resolve the flank in angular distance, including its steep neck.
    float rel=clamp((p.y-lip)/max(.0001,peak),.001,1.);
    float side=(abs(s-i)-width*sqrt(-log(rel)))*r*.39;
    float cap=mix(p.y-h,-join(-side,lip+peak-p.y,.022),smoothstep(.0,.04,p.y-lip));
    cap=min(cap,p.y-lip);
    float thick=.0075+.014*bell(p.y/.14);
    float wall=-join(thick-abs(x),-cap,.012);
    wall=join(wall,length(vec2(x,cap))-.016*lift,.009);
    float bead=length(vec3(x,(s-i)*r*.4,p.y-lip-peak))-(.021+.014*hash(id+4.))*lift*smoothstep(.08,.34,t);
    float sheet=join(wall,bead,.012);
    return join(water,sheet,.077*lift+.039);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0013;
    return normalize(k.xyy*surface(p+k.xyy*e)+k.yyx*surface(p+k.yyx*e)+
                     k.yxy*surface(p+k.yxy*e)+k.xxx*surface(p+k.xxx*e));
}
vec3 studio(vec3 d,vec3 p){
    vec3 v=normalize(d+p*.23);
    float x=v.x,y=v.y,z=v.z;
    if(uLightMode==2){x=-x;y+=.22*x;}
    vec3 sky=vec3(.005,.013,.026)+vec3(.023,.076,.14)*bell((y-.23)/.33);
    sky+=vec3(.14,.39,.66)*bell((x+.39)/.42)*bell((y-.39)/.23)*smoothstep(.0,.65,-z);
    sky+=vec3(1.,.52,.23)*bell((x-.65)/.32)*bell((y-.36)/.33)*1.8;
    sky+=vec3(.66,.91,1.)*6.*smoothstep(.91,.965,dot(v,normalize(vec3(-.91,.48,.2))));
    sky+=vec3(1.,.8,.62)*5.*bell((x-.23)/.05)*smoothstep(.25,.76,y);
    sky+=vec3(.45,.79,1.)*2.7*bell((y-.72)/.055)*smoothstep(-.2,.6,x);
    sky*=.17+.83*smoothstep(-.06,.05,y+.08+.11*x);
    sky+=vec3(.78,.9,1.)*4.8*bell((x+.38)/.11)*smoothstep(.2,.6,z);
    sky+=vec3(.35,.69,.79)*.52*bell((y+.64)/.2);
    if(uLightMode==3)sky=sky*.43+vec3(2.8,3.7,4.6)*bell((y-.37)/.19)*max(0.,-z);
    return sky;
}
vec3 shade(vec3 p,vec3 rd,vec3 n,bool drop){
    vec3 reflection=reflect(rd,n);
    vec3 transmission=refract(rd,n,.7502);
    float fresnel=.021+.979*pow(clamp(1.+dot(rd,n),0.,1.),5.);
    vec3 bed=vec3(.002,.009,.021)+vec3(.004,.018,.027)*bell((p.x+.49)/.86);
    vec3 through=studio(normalize(2.*transmission-rd),p)*vec3(.58,.87,.95);
    float wall=drop?1.:smoothstep(.016,.135,p.y);
    if(wall>0. && !drop){
        vec3 ray=normalize(mix(rd,transmission,.57));
        vec2 q=p.xz+ray.xz*(p.y/max(.13,-ray.y));
        vec2 e=vec2(.004,0);
        float hx=pool(q+e,length(q+e))-pool(q-e,length(q-e));
        float hz=pool(q+e.yx,length(q+e.yx))-pool(q-e.yx,length(q-e.yx));
        vec3 pn=normalize(vec3(-hx,.008,-hz));
        vec3 distant=studio(reflect(ray,pn),vec3(q.x,0,q.y));
        through=.45*through+.31*distant*vec3(.48,.87,.99)+bed*.4;
    }
    vec3 c=mix(mix(bed,through,wall),studio(reflection,p),fresnel+.042*(1.-fresnel));
    if(!drop){
        // A glancing reflected ray meets the shadowed inner wall or the bright lip.
        float along=dot(p.xz,reflection.xz);
        float disc=along*along-dot(reflection.xz,reflection.xz)*(dot(p.xz,p.xz)-base*base);
        float travel=(-along-sqrt(max(disc,0.)))/max(.001,dot(reflection.xz,reflection.xz));
        float ht=travel*reflection.y+p.y;
        float mask=smoothstep(0.,.065,disc)*smoothstep(.0,.065,travel)*lift*(1.-wall);
        float edge=.33*lift;
        vec3 bounce=vec3(.016,.066,.09)+vec3(.21,.41,.55)*bell((ht-edge)/.047);
        c=mix(c,bounce,mask*.72*(1.-smoothstep(edge,edge+.13,ht)));
        c*=1.-.28*lift*bell((length(p.xz)-base)/.16)*(1.-wall);
    }
    if(t<.045 && !drop){
        vec3 delta=vec3(0,.144-4.22*t-1.76*t*t,0)-p;
        float off=length(delta-reflection*dot(delta,reflection));
        vec3 hit=reflection*(dot(delta,reflection)-sqrt(max(0.,sq(.145)-sq(off))))-delta;
        vec3 nn=hit/max(.001,length(hit));
        vec3 mirrored=studio(reflect(reflection,nn),p);
        vec3 lens=studio(normalize(2.*refract(reflection,nn,.7502)-reflection),p);
        c=mix(c,.11*mirrored+.27*lens,.65*(1.-smoothstep(.12,.15,off))*(1.-smoothstep(.0,.045,t)));
    }
    return c;
}
void sphere(vec3 ro,vec3 rd,vec3 center,float r,inout float depth,inout vec3 n){
    vec3 delta=center-ro;
    float b=dot(delta,rd);
    vec3 off=b*rd-delta;
    float disc=r*r-dot(off,off);
    if(disc>0. && b-sqrt(disc)<depth){
        depth=b-sqrt(disc); n=normalize(off-rd*sqrt(disc));
    }
}
vec3 render(vec2 uv){
    vec3 rd=normalize(vec3(0,-.37,-1));
    vec3 ro=vec3(uv.x,.288,0.)+vec3(0,-rd.z,rd.y)*uv.y-3.*rd;
    if(uCamMode==1)ro+=vec3(-.36,.08,.29);
    float nearest=20.;
    vec3 dn=vec3(0,1,0);
    if(t<.14)sphere(ro,rd,vec3(0,.144-4.22*t-1.76*t*t,0),.145,nearest,dn);
    if(t>.47 && t<2.11)for(int j=0;j<15;j++){
        float id=float(j),a=(TAU*id-.55)/15.;
        for(int k=0;k<5;k++)a-=(sector(a)-id)*TAU/(15.+2.61*cos(3.*a+.4)+2.7*cos(5.*a));
        float release=.47+.235*hash(id+7.);
        float age=t-release;
        if(age<0.||age>1.4||hash(id+17.)<.135)continue;
        float h=height(a,id,rise(release),release,1.);
        float r=radius(a,h,foot(release),rise(release),release);
        for(int k=0;k<2;k++){
            float u=age;
            if(u<=0.|| (k==1&&hash(id)<.44))continue;
            float y=h+u*(1.06+.29*hash(id+5.)-.36*float(k))-1.76*u*u;
            float dist=r+u*(.35+.13*hash(id+8.));
            float size=(.014+.022*hash(id+4.))*(k==1?.43:1.);
            if(y>-size-.06)sphere(ro,rd,vec3(dist*cos(a),y,dist*sin(a)),size*smoothstep(0.,.032,u),nearest,dn);
        }
    }
    float ground=-ro.y/rd.y;
    float z=min(max(ground-.86/(-rd.y),3.-1.57),ground-.18);
    for(int k=0;k<245;k++){
        if(z>=nearest||z>ground+.55)break;
        vec3 p=ro+rd*z;
        float d=surface(p);
        if(d<.00055)return shade(p,rd,normalAt(p),false);
        z+=max(.00019,d*.42);
    }
    if(nearest<20.)return shade(ro+rd*nearest,rd,dn,true);
    vec3 p=ro+rd*ground;
    return shade(p,rd,normalAt(p),false);
}
void main(){
    phase=fract(uTime/3.);
    // Ease into high-speed photography around impact. Reset in still water.
    float clockTime=phase*3.;
    float offset=.285*(1.-smoothstep(0.,1.2,clockTime)+smoothstep(1.94,3.,clockTime));
    t=mod(clockTime+offset,3.)-.435;
    lift=rise(t); base=foot(t);
    float pix=max(2.67/uResolution.x,2./uResolution.y)*(uCamMode==1?.445:1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec3 c=.5*(render((uv+vec2(-.23,.19))*pix)+render((uv+vec2(.23,-.19))*pix));
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    c=sqrt(clamp(c,0.,1.));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
