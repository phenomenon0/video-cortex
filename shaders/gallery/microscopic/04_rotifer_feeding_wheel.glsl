#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
out vec4 fragColor;

const float TAU=6.283185307;
float t,px,clench,beat;
vec2 key;
vec3 glass,ice,gold;
mat2 rot(float a){float c=cos(a),s=sin(a); return mat2(c,s,-s,c);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 v){
    uvec2 u=uvec2(ivec2(v));
    uint k=u.x*18456823u+u.y*12820163u;
    k=(k^(k>>16))*2246822519u; k=(k^(k>>13))*3266489917u;
    return float(k^(k>>16))*2.3283064e-10;
}
float noise(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float cloud(vec2 p){
    return .54*noise(p)+.27*noise(rot(.73)*p*2.13)+.13*noise(p*4.51)+.06*noise(p*9.);
}
vec2 jitter(vec2 p){return vec2(cloud(p),cloud(p+28.))-.5;}
// A section of translucent cytoplasm, with refractive inclusions of varying diameter.
vec3 beads(vec2 p,float blur){
    vec2 id=floor(p),q=fract(p)-.5;
    float h=hash(id);
    q+=.47*(vec2(hash(id+127.),hash(id-45.))-.5);
    float r=.05+.19*h*h,d=length(q),s=dot(q,key)/max(.001,d);
    float w=.048+blur;
    return (glass*(.06+.12*s*s)+ice*.6*sq(max(0.,s)))*bell((d-r)/w)*(.048/w)*h+
        gold*.3*bell(d/r)*smoothstep(.77,1.,hash(id+6.));
}
vec3 tissue(vec2 p,float focus){
    vec2 q=p+.017*jitter(19.*p);
    float v=cloud(q*19.),b=noise(q*103.),g=noise(q*248.);
    float clusters=cloud(q*39.+12.);
    float fine=noise(q*183.+b*.55);
    return glass*(.036+.32*sq(v)*(.28+b)+.085*g*g*focus)+
        ice*focus*(.114*sq(fine)*smoothstep(.27,.68,clusters)+.15*sq(smoothstep(.6,.91,g))*v)+
        (.13+v*v)*(beads(q*14.,.07)+focus*(beads(q*38.,.014)+beads(q*92.,.045)))+
        gold*sq(smoothstep(.48,.83,v))*(.11+.75*b*b);
}
vec3 film(float d,float s,float w,float rough){
    float l=.15+.85*sq(.5+.5*s);
    return rough*(ice*l*(.73*bell(d/w)+.26*bell((d+.013)/(w*1.45)))+
        glass*(.19+.27*abs(s))*bell((d+.006)/.023)+gold*.24*bell((d-.004)/w)*max(-s,0.));
}
float seg(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a; vec2 z=p-a-v*clamp(dot(p-a,v)/max(dot(v,v),1.e-9),0.,1.);
    return dot(z,z);
}
// Trochal band. Each rooted cilium sweeps and curls back with its neighbours.
vec3 fringe(vec2 p,float side,float focus,float front){
    vec3 sum=vec3(0);
    if(abs(p.x)>1.76||abs(p.y)>1.54||front*p.y < (front>0.?-.36:-.68)||
       (front<0. && p.y< -1.1))return sum;
    // The lower half of the band cannot project into the far field.
    if(front>0. && p.y<-.16)return sum;
    for(int i=0;i<86;i++){
        float id=float(i)+front*100.+side*35.;
        float h=hash(vec2(id,7)),k=hash(vec2(id,3));
        float a=3.14159265*(float(i)+.15+.68*h)/86.*front;
        vec2 n=vec2(cos(a),sin(a)),b=vec2(-n.y,n.x);
        vec2 root=(.935+.065*k)*n*vec2(1,.62);
        vec2 delta=p-root;
        if(dot(delta,delta)>.94)continue;
        vec2 mid=(.32*n+.16*side*b)*vec2(1,.62)+vec2(0,.31);
        if(seg(delta,vec2(0),mid)>.28)continue;
        float wave=10.*a-beat+1.06*sin(3.*a+t)+.49*h+.39*sin(5.*a-2.*t);
        float span=(.73+.27*h)*(.90+.10*cos(wave))*(1.-.16*clench);
        // The displacement is linear in sin(theta) and cos(theta).
        vec2 power=.09*n*vec2(1,.62);
        vec2 recovery=side*b*.24*vec2(1,.62)-vec2(0,.105);
        vec2 tip=span*(mid+power*cos(wave-1.65)+recovery*sin(wave-1.65));
        if(seg(delta,vec2(0),tip)>.073)continue;
        float blur=.0022+.014*(1.-focus)+.007*max(0.,n.y)+.002*k;
        vec2 last=root;
        float nearest=1.,along=0.;
        for(int j=1;j<=6;j++){
            float u=float(j)/6.;
            float theta=wave-1.65*u;
            vec2 cur=root+(u*span)*(mid+power*cos(theta)+recovery*sin(theta));
            float d=seg(p,last,cur);
            if(d<nearest){nearest=d;along=u;}
            last=cur;
        }
        float width=blur+.003*(1.-along)+px*1.42;
        float intensity=exp(-nearest/(width*width))*(1.-.55*along)*.011/width;
        float halo=exp(-nearest/.0017);
        float l=.26+.74*sq(.5+.5*dot(n,key));
        sum+=(mix(ice,gold,.32*k)*intensity+glass*.034*halo)*(.16+.63*h)*l;
    }
    return sum;
}
void crown(inout vec3 col,vec2 pos,float side,float focus){
    if(abs(pos.x)>1.76||pos.y>1.71||pos.y< -1.20)return;
    beat=side>0.?9.*t+.68*sin(3.*t):-8.*t+.93*sin(2.*t+.71);
    vec2 p=pos;
    p.y*=1.12+.14*side+.10*sin(t+side);
    p.y+=.041*sin(4.*p.x+side)+.019*sin(7.*p.x-t)*cos(3.*p.y);
    p.x+=.022*sin(6.*p.y+side*2.*t);
    col+=fringe(p,side,focus,1.);
    vec2 q=p*vec2(1,1./.62);
    if(dot(q,q)<2.04){
    q+=.055*jitter(4.*q)+.013*jitter(25.*q);
    float r=length(q);
    if(r<1.35){
        float a=atan(q.y,q.x+1.e-7),s=dot(q,key)/max(.001,r);
        float rim=r-1.+.013*sin(10.*a-beat)*smoothstep(.65,1.,r);
        float rough=.33+1.22*noise(q*36.)*cloud(q*7.);
        float ridges=.24+.58*noise(q*68.)+.18*cos(145.*a+5.*sin(8.*a)+r*12.);
        vec2 uv=q*.27+side*17.;
        vec3 flesh=tissue(uv,focus)*(.62+.57*r);
        // Radial fibre bundles under the folded margin.
        float lamella=noise(vec2(94.*cos(a+.08*r),94.*sin(a+.08*r)+3.6*r));
        float envelope=bell((r-.79)/.15);
        flesh+=envelope*(glass*.18*lamella+ice*.32*sq(lamella)*rough*max(.0,-s));
        flesh+=glass*(.08+.32*ridges)*bell((rim+.09)/.075)*rough;
        flesh+=film(rim*.27,s,.003+.004*(1.-focus),rough*1.13);
        flesh+=film((r-.74)*.27,-s,.006,rough*.28);
        flesh+=ice*.28*rough*bell((length(q+vec2(.07,-.12))-.55)/.11)*max(s,0.);
        col=col*(1.-.77*(1.-smoothstep(-.12,.03,rim)))+flesh*(1.-smoothstep(.05,.29,rim));
    }
    }
    col+=fringe(p,side,focus,-1.);
}
void neck(inout vec3 col,vec2 p){
    if(p.y>.117||abs(p.x)>.72)return;
    vec2 q=p+.019*jitter(p*9.)+.003*jitter(p*64.);
    float y=q.y,x=q.x-.067*sin(y*5.+.2*sin(t));
    float rad=.331+.134*smoothstep(.56,.96,-y)+.037*sin(5.*y+.14)+.027*bell((y+.57)/.125)
        +.148*bell((y+.086)/.227)+.02*clench*bell((y+.27)/.19);
    float d=abs(x)-rad;
    float w=.5+.5*sin(59.*y+.9*sin(13.*y)+x*x*16.);
    d+=.009*w+.012*noise(q*11.);
    d+=.035*bell((y+.426-.039*x)/.034)+.018*bell((y+.626+.08*x)/.026);
    float f=1.-smoothstep(-.085,.092,y);
    if(d<.09&&y<.092){
        vec3 c=tissue(q,.72);
        float curve=x/rad;
        c+=glass*(.06+.19*w*w)*bell((d+.04)/.066);
        c+=ice*.17*sq(noise(vec2(curve*29.,y*4.)))*bell((d+.1)/.08);
        c+=film(d,sign(x)*key.x,.004,.5+noise(q*60.));
        // Longitudinal retractors under the pleated integument.
        float fibres=curve+.072*sin(8.*y+.38*sin(t))+.024*sin(28.*y+curve*3.);
        float strip=bell((abs(fibres)-.713)/.122)+.6*bell((fibres+.39)/.082);
        float tendon=noise(vec2(75.*fibres+.59*noise(q*22.),11.*y));
        c+=ice*strip*(.025+.21*tendon*tendon)*(.68+.38*w);
        float lip=y+.425-.039*x+.028*curve*curve;
        c+=glass*bell(lip/.009)*(.043+.23*curve*curve);
        c*=1.-.3*bell((lip+.016)/.009);
        // Gut wall, suspended food vacuoles and the contracting mastax.
        if(y<-.45){
            vec2 gut=vec2(x+.025*sin(13.*y+t),y+.83+.026*cos(3.*t+6.*y));
            float sac=length(gut*vec2(1.,.55))-.159;
            c+=film(sac,-curve,.007,.48)*smoothstep(.48,.64,-y);
            for(int i=0;i<15;i++){
                float a=float(i)*2.4;
                vec2 off=vec2(.11*sin(a),.24*cos(a*2.1));
                off+=.012*vec2(cos(a+2.*t),sin(a+t));
                vec2 v=gut-off;
                float radius=.014+.048*hash(vec2(i,93));
                float b=length(v)/radius;
                c+=gold*(.065+.37*noise(q*60.))*bell(b)+
                   ice*.28*bell((b-1.)/.11)*max(0.,dot(v,key)/radius)*smoothstep(.45,.61,-y);
            }
        }
        // Paired grinding plates, hooked rami and muscle sheath of the mastax.
        vec2 jaw=rot(.095+.08*cos(3.*t))*vec2(x+.014*sin(t),y+.4+.012*sin(7.*t));
        float pulse=.5+.5*cos(7.*t+.69*sin(2.*t));
        float j=length(jaw*vec2(1.,1.16+.06*pulse));
        if(j<.212){
            float shade=dot(jaw,key)/max(.001,j);
            float shell=j-.159;
            float grain=noise(q*130.);
            float stria=noise(vec2(91.*jaw.x,15.*jaw.y+3.*j));
            c*=.54+.46*smoothstep(.11,.172,j);
            c+=film(shell,shade,.003,.63)*(1.-smoothstep(.178,.21,j)); 
            c+=bell((shell+.022)/.026)*(gold*(.11+.35*stria)+ice*.12*grain);
            vec2 z=vec2(abs(jaw.x)-.012-.019*pulse,jaw.y+.004*sin(77.*jaw.x)+.003*grain);
            z=rot(-.11-.25*pulse)*z;
            float hook=sqrt(seg(z,vec2(.008,-.061),vec2(.071,-.101)));
            float shaft=sqrt(seg(z,vec2(.071,-.101),vec2(.101,.044)));
            float rim=min(hook,shaft);
            c+=(ice*.36*bell(rim/.0041)+gold*.25*bell(rim/.011))*(.55+.55*grain);
            float yy=z.y+.30*z.x-.018+2.2*sq(z.x-.048);
            float dentin=.33+.67*noise(z*57.+sign(jaw.x));
            float edge=length(vec2((z.x-.04)/.049,yy/.077));
            float ribs=yy*(43.+218.*z.x)+.49*sin(33.*z.x)+.17*grain+.17*sin(87.*yy);
            float enamel=bell((fract(ribs)-.5)/.19)*(.17+1.04*bell((yy-.017)/.021));
            float cut=1.-smoothstep(.9,1.04,edge);
            c+=gold*(.09+.27*grain)*cut+ice*dentin*(.67*enamel*cut+.26*bell((edge-.99)/.076));
            c+=gold*(.12+.26*stria)*bell((edge-.86)/.43);
            c+=ice*.18*grain*bell((z.x-.078+.32*yy)/.008)*bell(yy/.068);
            c+=glass*.19*stria*bell((jaw.y+.083)/.048);
            c+=ice*.28*dentin*bell((length(z-vec2(.083,-.059))-.013)/.005);
        }
        col=mix(col,c+col*.36,f*(1.-smoothstep(.0,.033,d)));
    }
}
// Dorsal ganglion. The pigment cups are buried under the cuticle.
void brain(inout vec3 col,vec2 p){
    if(abs(p.x)>.32||abs(p.y+.215)>.205)return;
    vec2 q=rot(-.154)*vec2(p.x+.048,p.y+.212);
    q+=.012*jitter(q*17.);
    float d=length(q*vec2(.73,1.))-.112;
    float f=cloud(q*28.);
    col+=film(d,-q.y*6.,.006,.41*f)+glass*bell((d+.065)/.06)*f*.18;
    vec2 e=vec2(abs(q.x)-.108,q.y-.021+.006*sign(q.x));
    e=rot(.61)*e;
    float fleck=noise(q*178.);
    float spot=length(e*vec2(1.56,1.))-.015-.008*f+.006*(fleck-.5);
    float lens=.007+.004*sign(q.x);
    col*=.27+.73*smoothstep(-.007,.015,spot);
    col+=vec3(.68,.063,.018)*(.12+.54*f+.62*fleck)*(1.-smoothstep(-.014,lens,spot));
    col+=vec3(.64,.21,.08)*bell(spot/.009)*(.09+.64*noise(q*121.));
    col+=ice*bell((spot-.011)/.005)*max(0.,e.y*6.);
}
// Funnel narrows into a pulsing pharynx.
void throat(inout vec3 col,vec2 p){
    if(p.y>.107||p.y<-.38||abs(p.x)>.52)return;
    vec2 q=p+.012*jitter(16.*p);
    float u=-q.y;
    float f=smoothstep(-.09,.05,u)*(1.-smoothstep(.235,.362,u));
    if(f<=0.)return;
    float x=q.x+.05*sin(u*5.)+.012*sin(u*20.+t);
    float width=.045+.18*exp(-11.*(u+.04))+.011*cos(43.*u-4.*t);
    float d=abs(x)-width;
    float l=sign(x)*key.x;
    float folds=noise(vec2(8.*x/width,12.*u));
    vec3 c=glass*(.038+.15*folds)+film(d,l,.003,.32+.53*folds);
    float lumen=bell(x/(width*.61));
    col*=1.-.66*lumen*f;
    c*=1.-.78*lumen;
    c+=ice*.18*bell((d+.014)/.003)*folds;
    col+=c*f*(1.-smoothstep(.005,.05,d));
}
void pedicel(inout vec3 col,vec2 p,float side,float r){
    if(p.y>.11||p.y<-.41||abs(p.x)>.53)return;
    vec2 q=p+.015*jitter(15.*p);
    float u=-q.y;
    float x=q.x+side*u*.57;
    float d=abs(x)-r*(.94-.09*sin(7.7*u)-.53*smoothstep(.13,.36,u));
    float f=smoothstep(-.09,.05,u)*(1.-smoothstep(.092,.274,u));
    if(d<.05&&f>0.){
        vec3 c=tissue(q,.75);
        c+=film(d,sign(x)*key.x,.004,.54+noise(q*39.));
        c+=glass*.31*sq(noise(vec2(43.*(x+.17*d),u*8.)));
        col=mix(col,col*.39+c,f*(1.-smoothstep(.0,.036,d)));
    }
}
// Streamlines enter from the flanks and turn into the oral groove.
vec3 current(vec2 p,vec2 center,float side,float r){
    vec3 c=vec3(0);
    vec2 local=p-center;
    if(side*local.x<-.645||local.y<-.735||local.y>.89)return c;
    // Cull seven adjacent phases together against their swept radial interval.
    for(int group=0;group<22;group++){
        float u0=fract(float(group)/22.+t/TAU);
        if(u0>.982)continue;
        float a0=-.58+4.69*u0;
        vec2 axis=vec2(side*cos(a0),.81*sin(a0));
        float base=r+.076+.29*sq(1.-u0);
        if(u0<.69){
            if(seg(local,axis*(base-.117),axis*(base+.36))>.114)continue;
        }else if(u0<.955&&(abs(p.x)>.45||abs(p.y)>.62))continue;
        for(int i=0;i<7;i++){
            vec2 id=vec2(float(group*7+i),side);
            float u=fract(u0+.044*hash(id));
            float h=hash(id+84.),k=hash(id+56.);
            float a=-.65+4.69*u+.14*h;
            float radius=r+.076+.32*h*h+.29*sq(1.-u);
            radius=mix(radius,.234+.04*h,smoothstep(.45,.79,u));
            vec2 n=vec2(side*cos(a),.81*sin(a));
            vec2 z=center+radius*n+vec2(.023*sin(13.*u+63.*k),0);
            vec2 v=vec2(-side*sin(a),.81*cos(a));
            float turn=smoothstep(.68,.85,u);
            if(turn>0.){
                float depth=2.7*(u-.826)+.19*(1.-smoothstep(.68,.85,u));
                float spread=.009+.067*(1.-smoothstep(-.09,.134,depth));
                float path=-.05*sin(depth*5.)-.012*sin(depth*20.+t);
                z=mix(z,vec2(path+spread*side*(.21+.77*h),-depth),turn);
                v=mix(v,vec2(-.25*cos(depth*5.)-.24*cos(depth*20.+t),-1.),turn);
            }
            vec2 d=p-z;
            if(dot(d,d)>.008)continue;
            float w=.0012+.003*k*k+.013*sq(h)+.28*px;
            w=mix(w,.0017+.005*k*k+.28*px,turn);
            float g=seg(d,-v*mix(.008+.018*k*h,.014,turn),vec2(0));
            float l=exp(-dot(d,d)/sq(w))+.32*exp(-g/sq(w*.68))+.054*exp(-dot(d,d)/sq(w*3.));
            float fade=smoothstep(.045,.19,u)*(1.-smoothstep(.942,.982,u));
            c+=mix(ice,gold,smoothstep(.29,.69,k))*l*(.1+1.9*k*k)*(.003/w)*fade*(1.-.45*turn);
        }
    }
    return c;
}
vec3 dust(vec2 p,float blur){
    vec2 id=floor(p);
    float k=hash(id),h=hash(id+72.);
    float d=length(fract(p)-.5+.53*(vec2(k,h)-.5));
    return mix(glass,gold,k)*sq(hash(id-36.))*bell(d/(.01+.041*h*h+blur));
}
void main(){
    t=TAU*fract(uTime/3.);
    float scale=uCamMode==1?.8:2.;
    px=scale/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 screen=uv*scale;
    vec2 p=rot(-.43)*screen;
    p+=uCamMode==1?vec2(-.279,.157):vec2(.03,-.065);
    vec2 water=p;
    // Shorten the anterior body and displace its volume laterally.
    clench=sq(sq(.5+.5*cos(t-4.83)));
    float mobile=smoothstep(-.96,.07,p.y);
    p.x-=mobile*(.097*sin(t-.76)+.022*sin(2.*t+5.*p.y));
    p.y+=mobile*(.117*clench-.026*cos(t+.5));
    p.x*=1.-.045*clench*mobile;
    p=rot(.069*sin(t+.35)*mobile)*p;
    key=normalize(uLightMode==2?vec2(.98,-.25):uLightMode==3?vec2(.3,1.):vec2(-.4,.91));
    glass=vec3(.41,.73,.78);
    ice=vec3(.95,1.,.91);
    gold=vec3(1.14,.74,.35);
    if(uLightMode==2){ice=vec3(1.3,.91,.56);glass*=vec3(.7,.65,.82);}
    if(uLightMode==3){glass=vec3(.21,.51,.82);ice=vec3(.45,.87,1.25);}
    vec2 drift=vec2(cos(t),sin(t));
    vec2 bg=water+.026*drift;
    float mist=cloud(bg*1.7+jitter(bg*2.));
    vec3 col=vec3(.005,.015,.026)+glass*(.17*mist*mist+.024*cloud(bg*8.));
    col+=.14*dust(bg*3.,.09)+.29*dust((water-.032*drift)*8.,.021)+.24*dust(bg*19.,.008);
    vec2 left=p-vec2(-.306-.011*sin(t)-.032*uOpen+.023*clench,.11+.019*sin(2.*t));
    vec2 right=p-vec2(.287+.032*uOpen-.015*clench,.128+.018*cos(2.*t));
    if(uLightMode==3)col+=ice*.5*bell(length(p-vec2(.05,.29))/.56);
    neck(col,p);
    throat(col,p);
    pedicel(col,right,1.,.249);
    pedicel(col,left,-1.,.277);
    brain(col,p);
    crown(col,rot(.18+.049*cos(t))*right/.249,1.,.39);
    crown(col,rot(-.13+.067*sin(2.*t))*left/.277,-1.,1.);
    // Flow is anchored to the rim only inside the near field.
    vec2 flow=mix(p,water,.86*smoothstep(.37,.98,length(p*vec2(.83,1.))));
    col+=current(flow,p-left,-1.,.277)+current(flow,p-right,1.,.249);
    col+=.14*dust((water+.11*drift)*2.1,.085);
    col+=.07*glass*bell(length(water-vec2(-.75,.65))/.56)*(.28+mist);
    col+=.092*dust(water*1.7-.24*drift,.113);
    col*=1.-.37*dot(uv,uv);
    col*=.96+.08*hash(gl_FragCoord.xy);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    // Narkowicz ACES fit
    col=(col*(2.51*col+.03))/(col*(2.43*col+.59)+.14);
    fragColor=vec4(clamp(col+.018,0.,1.),1.);
}
