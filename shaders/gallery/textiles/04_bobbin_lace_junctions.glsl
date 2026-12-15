#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-04-bobbin-lace-junctions
// Torchon bobbin lace | paired twists feeding four-end cloth stitches on a pricked pillow.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265;
const float TAU=6.28318531;
vec2 screen(){return (gl_FragCoord.xy-.5*uResolution)/max(1.,min(uResolution.x,uResolution.y));}
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float mask(float d,float aa){return 1.-smoothstep(-aa,aa,d);}
uniform float uTime;
uniform int uLightMode,uCamMode;
uniform float uOpen;
const float R=.033,H=.96,W=1.64;
vec2 p,castDir;
float lint,lintZ;
float aa,shadow,occlusion,horizon;
struct Surface {float z;vec3 n;vec3 tangent;float arc;float side;float opacity;int kind;};
Surface hit;
// Project each span along the light onto the ground. Broaden the footprint with height.
vec3 previous;
void span(vec3 a,vec3 b,float r,float run,int kind){
    vec3 v=b-a;
    vec3 incoming=previous;
    previous=v;
    vec2 q=p-a.xy;
    vec2 d=v.xy-v.z*castDir;
    vec2 h=q+(a.z+.072)*castDir;
    float t=sat(dot(h,d)/max(1e-9,dot(d,d)));
    float pen=.009+.31*max(0.,a.z+t*v.z+.072);
    shadow=max(shadow,mask(length(h-d*t)-r,pen)*min(1.,1.7*r/pen));
    // Elevation of potential blockers in the key direction.
    vec2 slope=castDir*.72;
    vec2 path=v.xy-v.z*slope;
    vec2 start=q+a.z*slope;
    float m=sat(dot(start,path)/max(dot(path,path),1e-8));
    horizon=max(horizon,a.z+m*v.z+r*.9-max(0.,length(start-path*m)-r*.6)*1.4);
    float len=length(v.xy);
    vec2 axis=v.xy/len;
    float x=dot(axis,q),side=dot(vec2(-axis.y,axis.x),q);
    float dist=length(q-v.xy*sat(x/len));
    occlusion=max(occlusion,mask(dist-r,.066));
    // Escaped staple tips. Evaluate across the strand in its local transverse frame.
    if(kind==0&&dist<1.9*r&&q.y>=0.&&q.y<v.y){
        // Use the common row coordinate at segment boundaries for continuous hairs.
        float f=q.y/v.y;
        float arc=run+f*length(v);
        for(int i=0;i<2;i++){
            float seed=arc*6.3+float(i)*.319;
            float h=rnd(vec2(floor(seed),float(i)));
            float t=fract(seed);
            float lift=sin(t*PI);
            float y=(h<.5?-1.:1.)*r*(.76+(.24+.70*fract(h*117.))*lift+.055*sin(10.*t+29.*h));
            float hair=(1.-smoothstep(.00032,.00089+aa,abs(q.x-f*v.x-y)*axis.y))*lift;
            hair*=min(1.,.00064/aa);
            if(hair>lint){lint=hair;lintZ=a.z+f*v.z+.011;}
        }
    }
    if(dist>1.16*r+aa)return;
    if(kind==0){
        float along=sat(x/len);
        vec3 T=normalize(mix(normalize(incoming),normalize(v),along));
        vec3 B=normalize(vec3(-T.y,T.x,0.)),N=cross(T,B);
        float seed=run+sat(x/len)*length(v);
        float rad=r*(.63+.053*(noiseAt(vec2(seed*44.,11.))-.5));
        for(int strand=0;strand<3;strand++){
            float zeta=seed;
            vec3 offset=vec3(0);
            float f=0.,angle=0.;
            for(int it=0;it<3;it++){
                angle=zeta*28.+float(strand)*TAU/3.+.24*sin(11.*zeta);
                offset=.40*r*(B*cos(angle)+N*sin(angle));
                float w=dot(q-offset.xy,vec2(-axis.y,axis.x));
                f=sat((dot(q-offset.xy,axis)+normalize(v).z*sqrt(max(0.,rad*rad-w*w)))/len);
                zeta=run+f*length(v);
            }
            vec2 delta=q-offset.xy;
            float sd=length(delta-v.xy*sat(dot(delta,axis)/len))-rad;
            if(sd>aa)continue;
            vec2 lateral=delta-f*v.xy;
            float top=sqrt(max(0.,rad*rad-dot(lateral,lateral)));
            float z=a.z+v.z*f+offset.z+top;
            vec3 fiber=normalize(T+.37*(N*cos(angle)-B*sin(angle)));
            vec3 n=normalize(vec3(lateral,max(1e-6,top)));
            n=normalize(n-.82*fiber*dot(fiber,n));
            float coverage=mask(sd,aa);
            if(z>hit.z && coverage>.04){
                float old=hit.z>-.15?hit.opacity:0.;
                hit=Surface(z,n,fiber,zeta+float(strand)*7.,dot(lateral,B.xy)/rad,max(old,coverage),0);
            }else if(hit.z>-.15)hit.opacity=max(hit.opacity,coverage);
        }
        return;
    }
    if(dist>r+aa)return;
    float f=sat((x+v.z*sqrt(max(0.,r*r-side*side))/length(v))/len);
    vec2 lateral=q-f*v.xy;
    float height=sqrt(max(0.,r*r-dot(lateral,lateral)));
    float z=a.z+v.z*f+height;
    if(z>hit.z)hit=Surface(z,normalize(vec3(lateral,max(1e-6,height))),normalize(v),run+f*length(v),side/r,mask(dist-r,aa),kind);
}
vec3 lanes(int k,float t){
    float a=float(k)-1.5;
    float b=abs(a)<1.?-a:a;
    float c=2.*sign(b)-b;
    float d=abs(c)<1.?-c:c;
    float l=t<1.?a:t<2.?b:c;
    float r=t<1.?b:t<2.?c:d;
    float phase=PI*min(1.,t-min(2.,floor(t)));
    return vec3(.078*mix(l,r,.5-.5*cos(phase)),.11*(t-1.5),.035*(r-l)*(t>=1.&&t<2.?-1.:1.)*sin(phase));
}
// Ease the four ends through the crossing stations.
vec3 stitch(int k,float t){
    vec3 a=lanes(k,t);
    float edge=smoothstep(0.,.35,min(t,3.-t));
    vec3 b=.5*(lanes(k,max(0.,t-.16))+lanes(k,min(3.,t+.16)));
    a.x=mix(a.x,b.x,.58*edge);
    a.z*=1.025;
    a.x+=sign(a.x)*.012*(1.-edge);
    return a;
}
void node(vec2 id){
    vec3 origin=vec3(id*vec2(W,H),0);
    vec2 local=p-origin.xy;
    bool last=id.y==0.;
    if(abs(local.x)>1.13||local.y<-.44||(!last&&local.y>1.1))return;
    for(int k=0;k<4;k++){
        vec3 a=origin+stitch(k,0.);
        previous=vec3(0,1,0);
        // CTC permutes 0123 to 2301. At the next station each end
        // enters its original lane after the diagonal transfer.
        float run=float(k)*2.31+id.y*1.436;
        if(abs(local.x)<.39&&local.y<.43){
            for(int j=1;j<=36;j++){
                vec3 b=origin+stitch(k,float(j)/12.);
                span(a,b,R,run,0);run+=length(b-a);a=b;
            }
        }else {a=origin+stitch(k,3.);}
        float s=sign(a.x-origin.x),u=sign(a.x-origin.x-.078*s);
        run=float(k)*2.31+id.y*1.436+.43581;
        previous=vec3(0,1,0);
        if(last){
            vec3 end=a+vec3(.26*s+.08*u,1.,.03)*8.;
            previous=end-a;span(a,end,R,run,0);
        }else if(local.y>-.08&&local.x*s>-.23){
            for(int j=1;j<=48;j++){
                float t=float(j)/48.;
                float ph=2.*TAU*(t+.006*sin(TAU*t)*(rnd(id+s)-.5));
                float e=smoothstep(0.,.10,min(t,1.-t));
                vec2 side=mix(vec2(.039,0),.034*normalize(vec2(.63,-.64*s)),e);
                side.x+=.028*e*(1.-e);
                vec2 twist=side*u*cos(ph);
                float f=t-.033*sin(2.*PI*t);
                vec3 b=origin+vec3(s*mix(.090,W*.5-.090,f)+twist.x,.165+(H-.33)*t+twist.y,.034*u*sin(ph)-.004*e);
                span(a,b,R,run,0);run+=length(b-a);a=b;
            }
        }
    }
    if(last){
        vec3 foot=origin+vec3(0.,.163,-.072),head=foot+vec3(.040*(rnd(id+4.)-.5),.182+.058*rnd(id+6.),.37);
        span(foot,head,.016,0.,1);span(head,head+vec3(.0001,0,0),.064,0.,2);
    }
}
// Plain weave pillow cover, alternating crown order every pick.
vec3 pillow(vec2 uv){
    vec2 a=rot(.21)*uv;
    vec2 grid=a*vec2(40.,43.)+.26*vec2(noiseAt(a*8.),noiseAt(a*7.+5.));
    vec2 cell=floor(grid),f=fract(grid)-.5;
    bool warp=mod(cell.x+cell.y,2.)<1.;
    if(!warp){f=f.yx;cell=cell.yx;}
    float crown=sqrt(max(0.,1.-4.*f.x*f.x));
    float yarn=rnd(vec2(cell.x,warp?1.:2.));
    float streak=noiseAt(vec2(f.x*8.,f.y*2.)+cell*vec2(8.,2.));
    float relief=.51+.54*crown-.29*f.x+.26*(streak-.5)+.24*(yarn-.5)+.22*(rnd(cell)-.5);
    relief=mix(relief,.91,.44+.56*smoothstep(.14,.34,aa*42.));
    return vec3(.127,.217,.239)*relief*(.68+.62*fb(a*3.)+.31*(fb(a*80.)-.5));
}
vec3 metal(vec3 n,vec3 L){
    vec3 v=reflect(vec3(0,0,-1),n);
    float stripe=exp(-sq((v.y-.29*v.x+.36)/.14));
    float window=exp(-sq(length(v-L)/.36));
    float grain=noiseAt(p*287.);
    vec3 brass=mix(vec3(.82,.46,.12),vec3(1,.77,.34),grain*.52);
    return brass*(.18+.37*max(0.,n.y)+.28*stripe+.26*max(0.,dot(n,L))+.23*(1.-n.z))+
           vec3(1.,.92,.74)*window+.12*pow(1.-min(1.,n.z),4.);
}
vec3 sampleLace(vec2 offset){
    float scale=uCamMode==1?1.25:3.35;
    p=rot(-.31)*(screen()+offset/min(uResolution.x,uResolution.y))*scale-vec2(.04,uCamMode==1?-.04:.68);
    // Minor changes of pick spacing shared by both sides of every join.
    p+=.042*vec2(noiseAt(p*1.8),noiseAt(p*1.65+9.))-.021;
    aa=.52*scale/min(uResolution.x,uResolution.y);
    float phase=TAU*fract(uTime/3.);
    castDir=vec2(.93*cos(phase),.68+.31*sin(phase));
    if(uLightMode==2)castDir=vec2(-1.58,.29);
    if(uLightMode==3)castDir=vec2(.45,-1.45);
    vec3 L=normalize(vec3(castDir,uLightMode==2?.32:uLightMode==3?-.57:.89));
    lint=0.;lintZ=-9.;hit.z=-9.;hit.opacity=0.;shadow=0.;horizon=-1.;occlusion=0.;
    float row=min(0.,floor(p.y/H+.5));
    for(int j=-1;j<=1;j++){
        float y=row+float(j);if(y>0.)continue;
        float x=floor(p.x/W-.5*y+.5)+.5*y;
        for(int i=-1;i<=1;i++)node(vec2(x+float(i),y));
    }
    vec3 col=pillow(p)*(.87+.24*L.y)*(1.-.55*shadow)*(1.-.5*occlusion);
    if(hit.z>-.15){
        vec3 n=hit.n;
        float lam=max(0.,dot(n,L));
        float angle=asin(clamp(hit.side,-.999,.999));
        float twist=noiseAt(vec2(hit.arc*48.,angle*8.+hit.arc*64.));
        float fiber=noiseAt(vec2(hit.arc*97.,angle*16.+hit.arc*112.));
        float sheen=exp(-sq(dot(hit.tangent,normalize(L+vec3(0,0,1)))*5.));
        float vis=1.-.72*smoothstep(.011,.065,horizon-hit.z);
        float contact=.61+.39*smoothstep(-.018,.051,hit.z);
        vec3 c=vec3(.955,.84,.69)*(.31+.66*lam*vis+.13*n.z+.24*sheen*vis)*(.66+.39*twist+.29*fiber)*contact;
        if(uLightMode==3)c+=vec3(1.,.75,.46)*(.11+.61*sq(1.-max(0.,n.z)))*contact;
        if(hit.kind>0)c=metal(n,L);
        c-=.12*log(1.+exp(8.*(c-.94)));
        col=mix(col,c,hit.opacity);
    }
    if(lint>0.&&lintZ>hit.z)col=mix(col,vec3(.88,.774,.6),lint*.42);
    col*=1.-.24*smoothstep(.2,1.,length(screen()+vec2(.15,-.17)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec3 a=sampleLace(vec2(-.22,.24));
    vec3 b=sampleLace(vec2(.22,-.24));
    fragColor=vec4(.5*(a+b),1);
}
