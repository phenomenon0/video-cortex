#version 300 es
precision highp float;
precision highp int;
// 948   |   The melt
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const mat2 R=mat2(.8,.6,-.6,.8);
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float noise2(vec2 p){
    vec2 a=floor(p), f=p-a;
    f=f*f*(3.-2.*f);
    vec4 h=dot(a,vec2(1.,317.))+vec4(0,1,317,318);
    h=fract(h*.1031);
    h*=h+33.33;
    h=fract(h*(h+h));
    return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y)-.5;
}
float axis(float y){return .36*sin(y*3.48+.21)+.16*y;}
float bed(vec2 p){
    float a=noise2(p*3.3+21.);
    float b=noise2(R*p*7.7+a*.7);
    float y=p.y+.14*b+.12*a;
    float x=p.x-axis(y)+.27*a+.09*b;
    float bank=abs(x);
    float bar=cos(6.02*(y-.09)+x*2.);
    float h=-.094+.108*bar+.48*bank+.17*a+.095*b;
    float fold=abs(noise2((R*p)*vec2(11,5)+a));
    return .77*min(.43+.22*a,h)-(.054+.26*smoothstep(.16,.69,bank))*fold
      +.055*noise2(p*18.+b)+.027*noise2(R*p*39.);
}
float rough(vec2 p){
    vec2 q=R*p*vec2(80.,46.);
    return .022*abs(noise2(q))+.009*noise2(q*2.4)+.0045*noise2(p*315.)+.002*noise2(p*660.);
}
float relief(vec2 p){return bed(p)+rough(p);}
float shadow(vec3 p,vec3 l){
    float s=1.,t=.014;
    for(int i=0;i<13;i++){
        vec3 q=p+t*l;
        s=min(s, .5+6.*(q.z+.005-bed(q.xy))/t);
        t*=1.43;
        if(s<=0.)break;
    }
    return sat(s);
}
vec3 aces(vec3 c){return clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    float t=6.2831853*fract(uTime/3.);
    vec2 base=uv*(uCamMode==1?.4:1.)*vec2(1.,1.32);
    if(uCamMode==1)base+=vec2(.19,.15);
    vec3 V=normalize(vec3(0,-.76,1));
    vec3 L=normalize(uLightMode==3?vec3(.05,1,.38):uLightMode==2?vec3(1,.25,.21):vec3(-.85,.55,.74));
    vec3 sun=uLightMode==2?vec3(2.,.84,.39):vec3(2.02,1.61,.99);
    // A delayed head wave travels from the far inlet to the near basin.
    float phase=t-.51+.8*base.y;
    float w=.047-.105*cos(phase)+.018*base.y-.097*uOpen;
    float z=.455,old=z;
    vec2 p;
    for(int i=0;i<48;i++){
        p=base-vec2(0,.76*z);
        float gap=z-bed(p);
        if(gap<.001 || z<w-.021)break;
        old=z;
        z-=min(.14,gap*.5);
    }
    // Discard the submerged part of the viewing ray.
    if(z>=w-.021 || old>w+.02){
        float lo=z-.015,hi=old+.019;
        for(int i=0;i<6;i++){
            z=(lo+hi)*.5;
            if(z>relief(base-vec2(0,.76*z)))hi=z;else lo=z;
        }
        z=(lo+hi)*.5;
    }
    z=max(z,w);
    p=base-vec2(0,.76*z);
    float sh=shadow(vec3(p,z),L);
    vec3 col;
    if(z>w){
        vec2 e=vec2(uCamMode==1?.0015:.003,0);
        vec2 grad=vec2(relief(p+e)-relief(p-e),relief(p+e.yx)-relief(p-e.yx))/(2.*e.x);
        vec3 N=normalize(vec3(-grad,1));
        float wet=1.-smoothstep(.001,.042,z-w);
        float patchiness=noise2(p*9.)+.52*noise2(p*29.)+.29*noise2(p*79.)+.19*noise2(p*180.);
        float grain=noise2(p*470.)+.6*noise2(p*900.);
        float moss=smoothstep(.07,.22,z+.12*patchiness)*smoothstep(.32,.81,N.z+.26*patchiness+.14*grain);
        vec3 rock=mix(vec3(.046,.041,.039),vec3(.39,.315,.222),sat(.47+patchiness+grain*.37));
        vec3 grass=mix(vec3(.088,.094,.026),vec3(.44,.32,.069),sat(.58+patchiness+grain*.51));
        vec3 albedo=mix(rock,grass,moss)*(1.+grain*.51)*(1.-.58*wet);
        float ao=sat(.78+6.*(z-bed(p+vec2(.035,.02)))+rough(p)*8.);
        col=albedo*(vec3(.19,.265,.39)*(.27+.73*ao)+sun*sh*max(0.,dot(N,L)));
        // Thin, freshly wetted mineral faces catch a broken sky reflection.
        col+=wet*vec3(.11,.16,.2)*sq(sat(reflect(-V,N).z))*(.75+grain*.6);
    }else{
        float depth=max(0.,w-relief(p));
        float run=p.x-axis(p.y);
        float neck=exp(-10.*run*run-4.*sq(p.y-.08));
        float flux=neck*(.35+.65*abs(sin(phase)));
        // Advect two wave trains along the thalweg, reversing on the ebb.
        float travel=-9.*cos(phase);
        vec2 r=p*vec2(47,135);
        float a=noise2(r*.16+vec2(.5*sin(t),cos(t)));
        float b=noise2(vec2(run*32.,p.y*8.+travel*.14)+a);
        vec2 wave=vec2(noise2(r+a*2.+vec2(cos(t*2.),sin(t*2.))),noise2(r*1.7+vec2(sin(t*3.),cos(t*3.))));
        float wake=sin(p.y*113.+travel+7.*b+3.*sin(run*31.+a*3.));
        vec3 W=normalize(vec3(.105*wave.x+.085*b,.155*wave.y+.088*a+.047*flux*wake,1));
        vec3 refl=reflect(-V,W);
        float occlusion=0.;
        for(int k=1;k<5;k++){
            float d=.021*float(k*k);
            occlusion=max(occlusion,(bed(p+d*refl.xy)-w)/d);
        }
        float mirror=smoothstep(.39,.97,occlusion-wave.y*.33);
        float lane=exp(-6.*sq(p.x+.25)-2.8*sq(p.y-1.03));
        float glint=exp(-152.*sq(refl.x+.026)-365.*sq(refl.z-.698));
        float fleck=noise2(p*412.+wave);
        vec3 bottom=vec3(.24,.193,.108)*(.77+fleck+.48*b+.31*wave.y);
        vec3 trans=exp(-depth*vec3(40.,19.,14.));
        vec3 sea=mix(vec3(.025,.365,.278),vec3(.002,.04,.065),smoothstep(.006,.227,depth+.017*b));
        col=mix(sea*(1.+.26*b),bottom,trans)*(.22+.78*sh);
        col*=1.-.44*mirror;
        col+=vec3(.19,.34,.51)*(.035+.097*smoothstep(.67,.91,refl.z))*(1.-.93*mirror);
        col+=vec3(1,.81,.53)*sh*(glint*(.059+2.1*lane)+.094*lane);
        float froth=smoothstep(.52,.91,b+.47*fleck+.2*wake+.25*flux);
        col+=vec3(.72,.88,.86)*(.28+.72*sh)*(.52*froth*flux+.24*exp(-depth*123.)*(.53+fleck));
    }
    col=mix(col,vec3(.43,.55,.66),.083*smoothstep(.15,1.6,base.y));
    col=pow(aces(col*(1.-.155*dot(uv,uv))),vec3(.4545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1);
}
