#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-03-pine-cone-opening-with-scale-angle
// Pine seed cone | helically inserted, hinged woody scales with exposed apophyses.
// uResolution: viewport in pixels. Optional uOpen: -1 closed, 0 partly open, +1 fully open.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uOpen;
out vec4 fragColor;

const float PI=3.14159265;
const float TAU=6.28318531;
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float gauss(float x){return exp(-x*x);}
float cross2(vec2 a,vec2 b){return a.x*b.y-a.y*b.x;}
float pixel(){return 2./min(uResolution.x,uResolution.y);}
vec2 viewport(){return (2.*gl_FragCoord.xy-uResolution)*(.5*pixel());}
// All primitives are intersected along the camera's z axis. Shading uses the
// foremost intersection, including across separate whorls and branch junctions.
struct Hit { float z; vec3 normal; vec2 uv; float id; float seed; };
Hit blank(){return Hit(-100.,vec3(0,0,1),vec2(0),0.,0.);}
vec3 project(vec3 p,float pitch){
    float c=cos(pitch),s=sin(pitch);
    return vec3(p.x,p.y*c-p.z*s,p.y*s+p.z*c);
}
void tube(inout Hit h,vec2 p,vec3 a,vec3 b,float ra,float rb,float id,float seed){
    vec3 ba=b-a;
    float length3=max(length(ba),1e-7);
    vec3 along=ba/length3;
    vec3 w=vec3(p-a.xy,0.);
    float fromA=dot(w,along);
    float taper=(rb-ra)/length3;
    float r=ra+taper*fromA;
    vec3 transverse=w-along*fromA;
    vec3 ray=vec3(0,0,1)-along*along.z;
    float slope=taper*along.z;
    float A=dot(ray,ray)-slope*slope;
    float B=dot(transverse,ray)-r*slope;
    float C=dot(transverse,transverse)-r*r;
    float disc=B*B-A*C;
    if(disc>=0. && A>.00001){
        float dz=(-B+sqrt(disc))/A;
        float s=fromA+dz*along.z;
        if(s>=0. && s<=length3 && a.z+dz>h.z){
            vec3 local=w+vec3(0,0,dz)-along*s;
            vec3 n=normalize(local-along*(ra+taper*s)*taper);
            h=Hit(a.z+dz,n,vec2(s/length3,atan(n.x,n.z)),id,seed);
        }
    }
    for(int i=0;i<2;i++){
        vec3 center=i==0?a:b; float radius=i==0?ra:rb;
        vec2 off=p-center.xy;
        float cap=radius*radius-dot(off,off);
        if(cap<=0.)continue;
        float dz=sqrt(cap);
        vec3 normal=vec3(off,dz)/max(radius,1e-8);
        float axial=dot(normal,along);
        if((i==0 && axial>0.)||(i==1 && axial<0.))continue;
        if(center.z+dz>h.z)h=Hit(center.z+dz,normal,vec2(float(i),atan(normal.x,normal.z)),id,seed);
    }
}
struct Vertex { vec3 pos; vec2 uv; };
void triangle(inout Hit h,vec2 p,Vertex a,Vertex b,Vertex c,float id,float seed){
    vec2 ab=b.pos.xy-a.pos.xy,ac=c.pos.xy-a.pos.xy;
    float det=cross2(ab,ac);
    if(abs(det)<1e-8)return;
    vec2 ap=p-a.pos.xy;
    float u=cross2(ap,ac)/det,v=cross2(ab,ap)/det,w=1.-u-v;
    if(min(w,min(u,v))<0.)return;
    float z=w*a.pos.z+u*b.pos.z+v*c.pos.z;
    if(z<=h.z)return;
    vec3 n=normalize(cross(b.pos-a.pos,c.pos-a.pos))*sign(det);
    h=Hit(z,n,w*a.uv+u*b.uv+v*c.uv,id,seed);
}
vec3 backdrop(vec2 p,vec3 dark,vec3 light,float seed){
    // Defocused canopy gaps and out-of-focus branches at two depth planes.
    vec2 q=mat2(.8,.6,-.6,.8)*p+seed;
    float shade=.48*noise2(q*1.25)+.34*noise2(p*2.7-seed)+.18*noise2(q*5.3+6.);
    vec3 c=mix(dark,light,smoothstep(.25,.77,shade));
    for(int i=0;i<8;i++){
        float k=float(i),r=hash(vec2(k,seed));
        float x=-1.9+.48*k+.37*r+(.18-r*.59)*p.y+.026*sin(4.*p.y+k);
        c=mix(c,dark,.22*gauss((p.x-x)/(.027+.073*r)));
    }
    vec2 grid=q*3.1,cell=floor(grid);
    vec2 d=fract(grid)-.24-.50*vec2(hash(cell),hash(cell+13.));
    float bokeh=1.-smoothstep(.123,.262,length(d));
    c+=vec3(.155,.156,.129)*bokeh*smoothstep(.52,.90,hash(cell+9.))*(.35+.65*shade);
    return c;
}
float pitch;
const vec3 Y=vec3(0,1,0);
struct Scale {vec3 root,R,S;float len,w,a,seed;};
Scale scaleAt(float j){
    float s=(j+.5)/71.,r=hash(vec2(j,7.)),q=hash(vec2(j,31.));
    float az=j*2.399963+.34+.052*(q-.5);
    float y=mix(-.542,.57,s);
    float form=pow(max(.001,sin(PI*s)),.73)*(1.17-.34*s);
    form+=.28*exp(-s*9.);
    float len=(.132+.316*form)*(1.+.085*(r-.5));
    float cycle=.5-.5*cos(TAU*fract(uTime/3.)+.40*(s-.5));
    float open=clamp(.10+.82*cycle+uOpen,0.,1.);
    float angle=mix(.53-.26*s,1.14-.36*s,open)+.065*(q-.5)-.18*exp(-s*11.);
    vec3 R=vec3(sin(az),0,cos(az));
    return Scale(Y*y+R*mix(.078,.009,s),R,vec3(R.z,0,-R.x),len,(.062+.085*form+.022*exp(-s*10.))*(1.+.11*(q-.5)),angle,r);
}
Vertex pointAt(Scale b,float t,float phi){
    float u=sin(phi),v=cos(phi);
    float warp=sin(5.*u+38.*b.seed+8.*t);
    float bend=b.a+.16*(t-.5);
    vec3 dir=b.R*sin(bend)+Y*cos(bend),outward=b.R*cos(bend)-Y*sin(bend);
    float wing=(.24+.76*smoothstep(.0,.59,t))*(1.-pow(clamp((t-.73)/.27,0.,1.),2.15));
    float boss=gauss((t-.815)/.132);
    float cap=1.-smoothstep(.87,1.,t);
    float thick=(.092+.176*boss)*cap;
    float ridge=gauss((t-.797+.052*abs(u))/.058);
    float spine=gauss((t-.80)/.054)*gauss((u-.11*warp)/.185);
    float relief=(.19*boss*(1.-sqrt(.012+u*u))+.07*t*(1.-u*u)+
                  max(v,0.)*(.044*ridge+.092*spine))*cap-.16*t*t*t;
    vec3 p=b.root+dir*(b.len*t)+b.w*(b.S*wing*(u+.04*warp)+outward*(relief+v*thick+.025*warp*t*cap));
    return Vertex(project(p,pitch),vec2(phi,t));
}
Hit specimen(vec2 p){
    Hit h=blank();
    tube(h,p,vec3(-1.7,-1.07,-.32),vec3(-.26,-.746,-.19),.085,.052,1.,.3);
    tube(h,p,vec3(-.26,-.746,-.19),vec3(-.102,-.67,-.12),.052,.049,1.,.1);
    tube(h,p,vec3(-.102,-.67,-.12),project(vec3(0,-.53,0),pitch),.049,.065,1.,.1);
    tube(h,p,project(vec3(0,-.59,0.),pitch),project(vec3(0,.58,0.),pitch),.095,.016,1.,.6);
    // Paired needles spring from short shoots along the supporting twig.
    if(p.x<.48 && p.y<.30){
        for(int i=0;i<24;i++){
            float j=float(i),r=hash(vec2(j,3.)),q=hash(vec2(j,9.));
            float x=-.60-.69*r;
            vec3 base=vec3(x,-.746+.225*(x+.26),-.19+.09*(x+.26));
            float a=.87+q*2.40;
            vec2 D=vec2(cos(a),sin(a)),N=vec2(-D.y,D.x);
            float len=.36+.45*hash(vec2(11,j)),t=dot(D,p-base.xy)/len;
            if(t<0.||t>1.)continue;
            float bend=(hash(vec2(7,j))-.5)*.28;
            for(int k=0;k<2;k++){
                float rN=.0056*(1.-t*t*t);
                float u=(dot(p-base.xy,N)-bend*t*t-float(k)*(.010*t+.053*t*t))/rN;
                float z=base.z+.49*(r-.41)*t;
                if(abs(u)<1. && z>h.z)h=Hit(z,vec3(N*u,sqrt(1.-u*u)),vec2(t,u),3.,j);
            }
        }
    }
    if(abs(p.x)>.70||abs(p.y)>.87)return h;
    for(int i=0;i<71;i++){
        float j=float(i);
        Scale b=scaleAt(j);
        vec3 a=project(b.root,pitch),end=pointAt(b,1.,0.).pos;
        vec2 d=end.xy-a.xy;
        vec2 delta=p-a.xy-d*clamp(dot(p-a.xy,d)/max(dot(d,d),.00001),0.,1.);
        if(dot(delta,delta)>1.65*b.w*b.w||h.z>max(a.z,end.z)+1.3*b.w)continue;
        for(int row=0;row<16;row++){
            float t=float(row)*.0625;
            Vertex x=pointAt(b,t,-PI),y=pointAt(b,t+.0625,-PI);
            for(int k=1;k<=16;k++){
                float phi=-PI+TAU*float(k)/16.;
                Vertex z=pointAt(b,t+.0625,phi),w=pointAt(b,t,phi);
                triangle(h,p,x,w,z,2.,j);triangle(h,p,x,z,y,2.,j);
                x=w;y=z;
            }
        }
    }
    return h;
}
// Project the distal woody pads into the key light's penumbra.
float shade(vec3 p,vec3 light,float id){
    float occ=1.;
    for(int i=0;i<71;i++){
        if(float(i)==id)continue;
        Scale b=scaleAt(float(i));
        vec3 c=pointAt(b,.78,0.).pos-p;
        float depth=dot(c,light);
        if(depth<=0.)continue;
        vec3 side=project(b.S,pitch),axis=normalize(pointAt(b,1.,0.).pos-project(b.root,pitch));
        mat3 local=transpose(mat3(side,axis,cross(side,axis)));
        vec3 invR=1./(vec3(.94,.48,.30)*b.w+.11*depth);
        vec3 o=(local*c)*invR,d=normalize((local*light)*invR);
        float dist=length(o-d*max(0.,dot(o,d)));
        occ=min(occ,mix(1.,smoothstep(.52,1.31,dist),smoothstep(.0,.09,depth)));
    }
    return occ;
}
vec3 coneColor(vec2 p){
    Hit h=specimen(p);
    if(h.id==0.)return backdrop(p,vec3(.045,.106,.102),vec3(.51,.58,.435),24.);
    vec3 n=h.normal,albedo;
    float ao=.65;
    if(h.id==3.){
        albedo=mix(vec3(.026,.061,.020),vec3(.17,.203,.048),hash(vec2(h.seed,8.)));
        albedo*=.45+.56*smoothstep(.05,.23,h.uv.x)+.25*gauss(h.uv.y/.21);
    }else if(h.id==1.){
        vec2 wood=vec2(p.x+p.y,min(p.y+.746-.225*(p.x+.26),-.78*p.x+.36*(p.y+.56)));
        float bark=fbm(wood*vec2(18.,113.)+fbm(wood*38.)*2.);
        float crack=noise2(wood*vec2(38.,215.)+bark);
        n=normalize(n+vec3(bark-.5,crack-.5,0.));
        bark*=.56+.62*smoothstep(.19,.73,crack);
        albedo=mix(vec3(.05,.019,.008),vec3(.38,.19,.072),bark);
    }else{
        Scale b=scaleAt(h.seed);
        float t=h.uv.y,phi=h.uv.x,u=sin(phi);
        vec3 du=pointAt(b,t,phi+.018).pos-pointAt(b,t,phi-.018).pos;
        vec3 dt=pointAt(b,min(t+.002,1.),phi).pos-pointAt(b,max(t-.002,0.),phi).pos;
        n=normalize(cross(du,dt)+vec3(0,0,1e-12));if(dot(n,h.normal)<0.)n=-n; n=normalize(n+.18*h.normal);
        vec3 loc=vec3(p,h.z)-project(b.root,pitch);
        vec3 along=b.R*sin(b.a)+Y*cos(b.a);
        vec2 uv=vec2(dot(loc,project(b.S,pitch)),dot(loc,project(along*.86-cross(b.S,along)*.52,pitch)))*7.2+b.seed*91.;
        uv+=.014*fbm(uv*6.);
        float chip=fbm(uv*9.),pith=noise2(uv*57.+chip);
        float fiber=fbm(uv*vec2(35,5)+chip*.72);
        float face=smoothstep(.65,.72,t+.07*abs(u)+.07*(chip-.5));
        float keel=gauss((t-.797+.048*abs(u)+.036*(chip-.5))/.024);
        float scar=gauss((t-.79+.018*chip)/.048)*gauss((u+.07*(chip-.5))/.23);
        albedo=mix(vec3(.27,.084,.023),vec3(.32,.164,.084),face);
        float fissure=smoothstep(.69,.91,noise2(uv*vec2(20,4)+chip*1.5));
        float ash=smoothstep(.50,.72,chip+.14*(pith-.5));
        albedo=mix(albedo,vec3(.52,.369,.245),ash*face*.42);
        albedo*=1.-.41*fissure;
        // Bleached rim of exposed fibres around the central scar.
        albedo+=vec3(.13,.088,.048)*gauss((scar-.36)/.18)*smoothstep(.28,.68,chip);
        albedo*=max(.11,.2+.64*fiber+.65*chip+.29*(pith-.5)+.48*keel-1.04*scar)*(.7+.54*b.seed);
        n=normalize(n+normalize(du+vec3(1.e-10))*(fiber-.5)*.68+normalize(dt)*(pith-.5)*.29);
        ao=.10+.90*smoothstep(.32,.94,t);
    }
    vec3 L=normalize(uLightMode==3?vec3(.65,.43,-.8):uLightMode==2?vec3(-1,.23,.08):vec3(-.68,.86,.54));
    float shadow=shade(vec3(p,h.z),L,h.id==2.?h.seed:-1.);
    float diff=max(0.,dot(n,L));
    float spec=pow(max(0.,dot(n,normalize(L+vec3(0,0,1)))),18.);
    vec3 c=albedo*(vec3(.151,.175,.211)*(.85+.36*n.y)+vec3(1.28,1.08,.91)*diff*shadow)+.081*spec*shadow;
    c+=vec3(.146,.112,.076)*pow(max(0.,dot(n,normalize(vec3(1,.44,-.17)))),3.);
    c=c*ao+.002;
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));
}
void main(){
    pitch=uCamMode==1?-.06:.21;
    float k=uCamMode==1?.34:.823;
    vec2 p=mat2(.944,.33,-.33,.944)*viewport()*k;
    vec2 d=vec2(.21,.24)*pixel()*k;
    vec3 c=.5*(coneColor(p+d)+coneColor(p-d));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
